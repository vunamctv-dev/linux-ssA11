/* a11-screen: status panel drawn straight into /dev/fb0 for the Galaxy A11.
 *
 * fbcon cannot be used on this downstream MDSS driver: binding it deadlocks the
 * console lock while the driver waits for a commit. The panel runs in video mode,
 * so once it has been unblanked and panned once, plain writes to the framebuffer
 * memory show up on screen. This program does exactly that and redraws a few
 * lines of system status every few seconds, like a server's front display.
 *
 * It also owns the power key (grabbed exclusively, so elogind never sees it):
 *   short press        -> screen off / on (backlight + panel power)
 *   hold HOLD_MS (3 s) -> vibrate, show a message, clean poweroff
 */
#include <arpa/inet.h>
#include <dirent.h>
#include <fcntl.h>
#include <ifaddrs.h>
#include <linux/fb.h>
#include <linux/input.h>
#include <poll.h>
#include <net/if.h>
#include <netinet/in.h>
#include <signal.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/sysinfo.h>
#include <time.h>
#include <unistd.h>

#include "font8x16.h" /* static const unsigned char fontdata_8x16[4096] */

#define SCALE 3
#define CW (8 * SCALE)
#define CH (16 * SCALE)
#define INTERVAL 5
#define HOLD_MS 3000
#define SCREEN_TIMEOUT_MS 120000 /* screen turns itself off after 2 min without a key press */
#define BACKLIGHT "/sys/class/leds/lcd-backlight/brightness"
#define VIBRATOR "/sys/class/leds/vibrator"
#define SCREEN_CONF "/etc/conf.d/a11-screen"

static struct fb_var_screeninfo var;
static struct fb_fix_screeninfo fix;
static uint8_t *fbmem, *back;
static size_t fbsize;
static int fd = -1;
static volatile sig_atomic_t stop;
static int screen_on = 1;
static long saved_brightness = 127;

static uint32_t rgb(unsigned r, unsigned g, unsigned b)
{
	return ((r >> (8 - var.red.length)) << var.red.offset) |
	       ((g >> (8 - var.green.length)) << var.green.offset) |
	       ((b >> (8 - var.blue.length)) << var.blue.offset) |
	       (var.transp.length ? (((1u << var.transp.length) - 1) << var.transp.offset) : 0);
}

static void fill(int x0, int y0, int w, int h, uint32_t c)
{
	for (int y = y0; y < y0 + h && y < (int)var.yres; y++) {
		uint32_t *row = (uint32_t *)(back + (size_t)y * fix.line_length);
		for (int x = x0; x < x0 + w && x < (int)var.xres; x++)
			row[x] = c;
	}
}

static void glyph(int x0, int y0, unsigned char ch, uint32_t fg)
{
	const unsigned char *g = fontdata_8x16 + ch * 16;
	for (int r = 0; r < 16; r++)
		for (int b = 0; b < 8; b++)
			if (g[r] & (0x80 >> b))
				fill(x0 + b * SCALE, y0 + r * SCALE, SCALE, SCALE, fg);
}

static int line_no;
static void line(uint32_t fg, const char *fmt, ...)
{
	char buf[128];
	va_list ap;
	va_start(ap, fmt);
	vsnprintf(buf, sizeof(buf), fmt, ap);
	va_end(ap);
	int cols = var.xres / CW, y = 12 + line_no * (CH + 6);
	for (int i = 0; buf[i] && i < cols; i++)
		glyph(i * CW, y, (unsigned char)buf[i], fg);
	line_no++;
}

static int read_str(const char *path, char *out, size_t n)
{
	FILE *f = fopen(path, "r");
	if (!f) return -1;
	if (!fgets(out, n, f)) { fclose(f); return -1; }
	fclose(f);
	out[strcspn(out, "\n")] = 0;
	return 0;
}

static long read_long(const char *path, long dflt)
{
	char s[32];
	return read_str(path, s, sizeof(s)) ? dflt : strtol(s, NULL, 10);
}

static void wifi_link(char *ssid, size_t n, int *dbm)
{
	ssid[0] = 0; *dbm = 0;
	FILE *p = popen("iw dev wlan0 link 2>/dev/null", "r");
	if (!p) return;
	char l[256];
	while (fgets(l, sizeof(l), p)) {
		char *s;
		if ((s = strstr(l, "SSID: "))) { snprintf(ssid, n, "%s", s + 6); ssid[strcspn(ssid, "\n")] = 0; }
		if ((s = strstr(l, "signal: "))) *dbm = atoi(s + 8);
	}
	pclose(p);
}

/* CPU busy % since the previous call, from the aggregate line of /proc/stat. */
static int cpu_busy_pct(void)
{
	static unsigned long long prev_total, prev_idle;
	unsigned long long v[10] = { 0 };
	FILE *f = fopen("/proc/stat", "r");
	if (!f) return -1;
	int n = fscanf(f, "cpu %llu %llu %llu %llu %llu %llu %llu %llu %llu %llu",
		       &v[0], &v[1], &v[2], &v[3], &v[4], &v[5], &v[6], &v[7], &v[8], &v[9]);
	fclose(f);
	if (n < 4) return -1;
	unsigned long long total = 0, idle = v[3] + v[4]; /* idle + iowait */
	for (int i = 0; i < 8; i++) total += v[i]; /* guest fields are already in user */
	unsigned long long dt = total - prev_total, di = idle - prev_idle;
	int first = prev_total == 0;
	prev_total = total;
	prev_idle = idle;
	if (first || dt == 0) return -1;
	return (int)((dt - di) * 100 / dt);
}

/* Hottest CPU sensor (thermal zones named apc*), in tenths of a degree C; -1 if none. */
static long cpu_temp_dc(void)
{
	long best = -1;
	for (int i = 0; i < 64; i++) {
		char p[64], type[32];
		snprintf(p, sizeof(p), "/sys/class/thermal/thermal_zone%d/type", i);
		if (read_str(p, type, sizeof(type))) continue;
		if (strncmp(type, "apc", 3)) continue;
		snprintf(p, sizeof(p), "/sys/class/thermal/thermal_zone%d/temp", i);
		long t = read_long(p, -1);
		if (t > 1000) t /= 100; /* millidegrees -> tenths */
		if (t > best) best = t;
	}
	return best;
}

/* Login name shown on the panel: LOGIN_USER=... in /etc/conf.d/a11-screen (default "user"). */
static const char *login_user(void)
{
	static char name[33] = "user";
	char l[128];
	FILE *f = fopen(SCREEN_CONF, "r");
	if (!f)
		return name;
	while (fgets(l, sizeof(l), f)) {
		char *p = l, *e;
		if (strncmp(p, "LOGIN_USER=", 11))
			continue;
		p += 11;
		if (*p == '"' || *p == '\'')
			p++;
		e = p + strcspn(p, "\"' \t\r\n");
		*e = 0;
		if (*p && strlen(p) < sizeof(name))
			strcpy(name, p);
	}
	fclose(f);
	return name;
}

static void draw(void)
{
	const uint32_t bg = rgb(0, 0, 0), white = rgb(230, 230, 230), green = rgb(90, 220, 120),
		       cyan = rgb(90, 200, 230), yellow = rgb(240, 210, 80), grey = rgb(130, 130, 130),
		       red = rgb(240, 90, 90);
	fill(0, 0, var.xres, var.yres, bg);
	line_no = 0;

	char host[64] = "a11";
	gethostname(host, sizeof(host));
	host[sizeof(host) - 1] = 0;
	time_t now = time(NULL);
	struct tm tm;
	localtime_r(&now, &tm);
	char ts[32];
	strftime(ts, sizeof(ts), "%Y-%m-%d %H:%M:%S", &tm);

	line(green, "%s  Nura Linux", host);
	line(white, "%s", ts);

	struct sysinfo si;
	if (!sysinfo(&si)) {
		long up = si.uptime;
		line(white, "Uptime %ldd %02ld:%02ld", up / 86400, up / 3600 % 24, up / 60 % 60);
		int busy = cpu_busy_pct();
		long mhz = read_long("/sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq", 0) / 1000;
		long tc = cpu_temp_dc();
		char tbuf[16] = "";
		if (tc >= 0) snprintf(tbuf, sizeof(tbuf), "  %ldC", tc / 10);
		if (busy >= 0)
			line(busy >= 80 ? red : white, "CPU %d%%  %ldMHz%s", busy, mhz, tbuf);
		else
			line(white, "CPU --  %ldMHz%s", mhz, tbuf);
		unsigned long tot = si.totalram * si.mem_unit >> 20;
		unsigned long avail = tot;
		FILE *m = fopen("/proc/meminfo", "r");
		if (m) {
			char l[128];
			while (fgets(l, sizeof(l), m))
				if (sscanf(l, "MemAvailable: %lu kB", &avail) == 1) { avail >>= 10; break; }
			fclose(m);
		}
		line(white, "RAM %lu/%lu MB", tot - avail, tot);
	}

	long cap = read_long("/sys/class/power_supply/battery/capacity", -1);
	long temp = read_long("/sys/class/power_supply/battery/temp", -10000);
	char st[32] = "?";
	read_str("/sys/class/power_supply/battery/status", st, sizeof(st));
	if (cap >= 0)
		line(cap <= 15 ? red : yellow, "Pin %ld%% %s %.1fC", cap, st, temp / 10.0);

	line(grey, "------------------------------");

	struct ifaddrs *ifa0 = NULL, *ifa;
	int any = 0;
	if (!getifaddrs(&ifa0)) {
		for (ifa = ifa0; ifa; ifa = ifa->ifa_next) {
			if (!ifa->ifa_addr || ifa->ifa_addr->sa_family != AF_INET) continue;
			if (!strcmp(ifa->ifa_name, "lo")) continue;
			char ip[INET_ADDRSTRLEN];
			inet_ntop(AF_INET, &((struct sockaddr_in *)ifa->ifa_addr)->sin_addr, ip, sizeof(ip));
			line(cyan, "%-7s %s", ifa->ifa_name, ip);
			any = 1;
		}
		freeifaddrs(ifa0);
	}
	if (!any)
		line(red, "Chua co mang");

	char ssid[64];
	int dbm;
	wifi_link(ssid, sizeof(ssid), &dbm);
	if (ssid[0])
		line(green, "WiFi %s %ddBm", ssid, dbm);
	else if (!access("/sys/class/net/wlan0", F_OK))
		line(yellow, "WiFi: chua ket noi");
	else
		line(grey, "WiFi: chua co driver");

	line(grey, "------------------------------");
	line(grey, "Dang nhap: ssh %s@<IP>", login_user());

	memcpy(fbmem, back, fbsize);
}

static void on_signal(int s) { (void)s; stop = 1; }

static long now_ms(void)
{
	struct timespec ts;
	clock_gettime(CLOCK_MONOTONIC, &ts);
	return ts.tv_sec * 1000L + ts.tv_nsec / 1000000L;
}

static void write_sys(const char *path, const char *val)
{
	int f = open(path, O_WRONLY);
	if (f < 0) return;
	if (write(f, val, strlen(val)) < 0) { /* best effort */ }
	close(f);
}

static void vibrate(int ms)
{
	char b[16];
	snprintf(b, sizeof(b), "%d", ms);
	write_sys(VIBRATOR "/duration", b);
	write_sys(VIBRATOR "/activate", "1");
}

/* Panel on: unblank, pan once (video mode starts scanning out), restore backlight. */
static void panel_on(void)
{
	if (ioctl(fd, FBIOBLANK, FB_BLANK_UNBLANK)) perror("FBIOBLANK unblank (ignored)");
	var.xoffset = 0;
	var.yoffset = 0;
	if (ioctl(fd, FBIOPAN_DISPLAY, &var)) perror("FBIOPAN_DISPLAY (ignored)");
	char b[16];
	snprintf(b, sizeof(b), "%ld", saved_brightness > 0 ? saved_brightness : 127);
	write_sys(BACKLIGHT, b);
	screen_on = 1;
}

/* Panel off: remember brightness, backlight 0, power the panel down. */
static void panel_off(void)
{
	long b = read_long(BACKLIGHT, 127);
	if (b > 0) saved_brightness = b;
	write_sys(BACKLIGHT, "0");
	if (ioctl(fd, FBIOBLANK, FB_BLANK_POWERDOWN)) perror("FBIOBLANK powerdown (ignored)");
	screen_on = 0;
}

/* Find the input device that reports KEY_POWER (qpnp_pon) and grab it exclusively. */
static int open_power_key(void)
{
	for (int i = 0; i < 32; i++) {
		char path[32];
		snprintf(path, sizeof(path), "/dev/input/event%d", i);
		int k = open(path, O_RDONLY | O_CLOEXEC);
		if (k < 0) continue;
		unsigned long bits[KEY_MAX / (8 * sizeof(long)) + 1];
		memset(bits, 0, sizeof(bits));
		if (ioctl(k, EVIOCGBIT(EV_KEY, sizeof(bits)), bits) >= 0 &&
		    (bits[KEY_POWER / (8 * sizeof(long))] >> (KEY_POWER % (8 * sizeof(long)))) & 1) {
			if (ioctl(k, EVIOCGRAB, 1)) perror("EVIOCGRAB (continuing without grab)");
			return k;
		}
		close(k);
	}
	return -1;
}

/* Ask the kernel whether KEY_POWER is really down right now (guards against a lost release). */
static int power_key_down(int k)
{
	unsigned long st[KEY_MAX / (8 * sizeof(long)) + 1];
	memset(st, 0, sizeof(st));
	if (ioctl(k, EVIOCGKEY(sizeof(st)), st) < 0) return 0;
	return (st[KEY_POWER / (8 * sizeof(long))] >> (KEY_POWER % (8 * sizeof(long)))) & 1;
}

static void do_poweroff(void)
{
	if (!screen_on) panel_on();
	const uint32_t black = rgb(0, 0, 0), yellow = rgb(240, 210, 80);
	fill(0, 0, var.xres, var.yres, black);
	line_no = 10;
	line(yellow, "  Dang tat may...");
	memcpy(fbmem, back, fbsize);
	vibrate(300);
	pid_t pid = fork();
	if (pid == 0) {
		execl("/sbin/poweroff", "poweroff", (char *)NULL);
		_exit(127);
	}
}

int main(void)
{
	fd = open("/dev/fb0", O_RDWR);
	if (fd < 0) { perror("open /dev/fb0"); return 1; }
	if (ioctl(fd, FBIOGET_VSCREENINFO, &var) || ioctl(fd, FBIOGET_FSCREENINFO, &fix)) {
		perror("FBIOGET_*SCREENINFO");
		return 1;
	}
	if (var.bits_per_pixel != 32) {
		fprintf(stderr, "unsupported bpp %u\n", var.bits_per_pixel);
		return 1;
	}
	fbsize = (size_t)fix.line_length * var.yres;
	fbmem = mmap(NULL, fbsize, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
	if (fbmem == MAP_FAILED) { perror("mmap fb0"); return 1; }
	back = malloc(fbsize);
	if (!back) return 1;

	panel_on();

	struct sigaction sa;
	memset(&sa, 0, sizeof(sa));
	sa.sa_handler = on_signal; /* no SA_RESTART: poll() must return on SIGTERM */
	sigaction(SIGTERM, &sa, NULL);
	sigaction(SIGINT, &sa, NULL);
	signal(SIGCHLD, SIG_IGN);

	int key = open_power_key();
	fprintf(stderr, "a11-screen: %ux%u, line %u bytes, power key %s\n", var.xres, var.yres,
		fix.line_length, key >= 0 ? "grabbed" : "not found");

	long next_draw = 0, down_at = -1, shutdown_at = 0, last_activity = now_ms();
	int shutting_down = 0;
	while (!stop) {
		long t = now_ms();
		if (screen_on && !shutting_down && down_at < 0 && t - last_activity >= SCREEN_TIMEOUT_MS)
			panel_off();
		if (down_at >= 0 && !shutting_down && t - down_at >= HOLD_MS) {
			if (key >= 0 && power_key_down(key)) {
				shutting_down = 1;
				shutdown_at = t;
				do_poweroff();
			} else {
				down_at = -1; /* release was lost: not a real hold */
			}
		}
		if (shutting_down && t - shutdown_at > 60000) {
			/* poweroff did not happen: go back to normal operation */
			fprintf(stderr, "a11-screen: poweroff did not complete, resuming\n");
			shutting_down = 0;
			down_at = -1;
			next_draw = 0;
		}
		if (screen_on && !shutting_down && t >= next_draw) {
			draw();
			next_draw = t + INTERVAL * 1000;
		}
		long wait = screen_on && !shutting_down ? next_draw - t : 5000;
		if (screen_on && !shutting_down) {
			long off_in = last_activity + SCREEN_TIMEOUT_MS - t;
			if (off_in < wait) wait = off_in;
		}
		if (down_at >= 0 && !shutting_down) {
			long left = down_at + HOLD_MS - t;
			if (left < wait) wait = left;
		}
		if (wait < 0) wait = 0;

		struct pollfd p = { .fd = key, .events = POLLIN };
		int r = poll(&p, key >= 0 ? 1 : 0, (int)wait);
		if (r > 0 && (p.revents & (POLLERR | POLLHUP | POLLNVAL)) && !(p.revents & POLLIN)) {
			fprintf(stderr, "a11-screen: power key device lost\n");
			close(key);
			key = -1;
			down_at = -1;
			continue;
		}
		if (r <= 0 || !(p.revents & POLLIN))
			continue;
		struct input_event ev[16];
		ssize_t n = read(key, ev, sizeof(ev));
		for (ssize_t i = 0; i < n / (ssize_t)sizeof(ev[0]); i++) {
			if (ev[i].type == EV_SYN && ev[i].code == SYN_DROPPED) {
				/* events were lost: resync from the real key state */
				if (!power_key_down(key)) down_at = -1;
				continue;
			}
			if (ev[i].type != EV_KEY || ev[i].code != KEY_POWER) continue;
			if (ev[i].value == 1 && down_at < 0) {
				down_at = now_ms();
				last_activity = down_at;
			} else if (ev[i].value == 0 && down_at >= 0) {
				long held = now_ms() - down_at;
				down_at = -1;
				if (!shutting_down && held < HOLD_MS) {
					if (screen_on) panel_off();
					else { panel_on(); next_draw = 0; }
				}
			}
		}
	}
	if (!shutting_down) {
		if (!screen_on) panel_on();
		memset(fbmem, 0, fbsize);
	}
	return 0;
}
