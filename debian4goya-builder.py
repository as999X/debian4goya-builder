#!/usr/bin/env python3
"""debian4goya Builder - builds a Debian card (debian4goya) (or an image file) for the Samsung Galaxy Tab 3 Lite (SM-T110, goyawifi).

Run on your PC (Fedora or Debian/Ubuntu, x86_64):   python3 debian4goya-builder.py
Without a window (CLI):   python3 debian4goya-builder.py --cli --card /dev/sdX FIRMWARE   (or --image FILE, --fix-efi /dev/sdX)
  the options are those of debian4goya.sh (see --cli --help); settings through the environment, e.g.
  TABWIZ_DESKTOPS="phosh" TABWIZ_APPS="libreoffice vlc" MIRROR=... TABWIZ_REBUILD=1
It runs debian4goya.sh (next to this file) as root through pkexec, with the choices made here.

Needs: python3-gobject + GTK 3 (preinstalled on Fedora Workstation; Debian: sudo apt install python3-gi gir1.2-gtk-3.0).
"""
import os, sys, json, shlex, signal, subprocess, tempfile
HERE = os.path.dirname(os.path.abspath(__file__))
if len(sys.argv) > 1 and sys.argv[1] == "--cli":   # no window: debian4goya.sh with the same environment
    keep = [k for k in os.environ if k.startswith("TABWIZ_") or k in ("MIRROR",)]
    cmd = ["bash", os.path.join(HERE, "debian4goya.sh")] + sys.argv[2:]
    if os.geteuid() != 0:
        cmd = ["sudo", "--preserve-env=" + ",".join(keep)] + cmd if keep else ["sudo"] + cmd
    os.execvp(cmd[0], cmd)
import gi
gi.require_version("Gtk", "3.0")
from gi.repository import Gtk, GLib, Pango

HERE = os.path.dirname(os.path.abspath(__file__))
SCRIPT = os.path.join(HERE, "debian4goya.sh")

FIRMWARE_TEXT = (
    "<b>You need the stock firmware of the Galaxy Tab 2 7.0 Wi-Fi (GT-P3110), Android 4.0.4.</b>\n"
    "debian4goya (with the TouchWiz Next desktop) takes its pictures, sounds and fonts from YOUR copy of that firmware, on your PC. Nothing from Samsung "
    "is included.\n\n"
    "Download it yourself from a firmware site (search for <tt>GT-P3110 P3110XWBLH3 Android 4.0.4</tt>), for example "
    "<tt>MOT-P3110XWBLH3-20120912.zip</tt>, or the <tt>.tar.md5</tt> inside it. Then choose the file below.\n"
    "Optional, in the same folder: <tt>LegacySamsungBootanimation-for-stock-android.zip</tt> (boot animation) and "
    "<tt>Windows-7*.zip</tt> (icons)."
)

DESKTOPS = [
    # name, title, suggested, note (keep in step with system/tabwiz-desktops)
    ("phosh", "Phosh", True, "Phone desktop (GNOME). Tested on this tablet."),
    ("xfce", "XFCE", False, "X11, light, not made for touch."),
    ("cinnamon", "Cinnamon", False, "Heavy: slow on 512 MB."),
    ("kde", "KDE Plasma", False, "Heavy for 512 MB, not tested."),
    ("lxqt", "LXQt", False, "Not made for touch, not tested."),
    ("lxde", "LXDE", False, "Old, not made for touch, not tested."),
    ("mate", "MATE", False, "Not made for touch, not tested."),
    ("gnome", "GNOME", False, "Very heavy for 512 MB, not tested."),
    ("plasma-mobile", "Plasma Mobile", False, "MOBILE desktop (KDE). Experimental, NOT TESTED; may be missing or broken in Debian 13."),
    ("sxmo", "Sxmo", False, "MOBILE desktop (sway + scripts, no mouse needed). Experimental, NOT TESTED."),
]
PROGRAMS = [
    ("libreoffice", "LibreOffice (Writer, Calc, Impress)", False),
    ("gimp", "GIMP", False), ("vlc", "VLC", False), ("firefox", "Firefox ESR", False),
    ("inkscape", "Inkscape", False), ("audacity", "Audacity", False), ("mousepad", "Mousepad (text editor)", True),
]


def removable_disks():
    try:
        out = subprocess.run(["lsblk", "-J", "-b", "-d", "-o", "NAME,SIZE,MODEL,TRAN,RM,TYPE"], capture_output=True, text=True).stdout
        disks = json.loads(out)["blockdevices"]
    except Exception:
        return []
    res = []
    for d in disks:
        if d.get("type") != "disk":
            continue
        rm = str(d.get("rm")) in ("1", "True", "true")
        if not (rm or d.get("tran") in ("usb", "mmc") or d["name"].startswith("mmcblk")):
            continue
        gb = int(d.get("size") or 0) / 1e9
        res.append(("/dev/" + d["name"], f"/dev/{d['name']}  {gb:.1f} GB  {(d.get('model') or '').strip()}"))
    return res


class Builder(Gtk.Window):
    def __init__(self):
        super().__init__(title="debian4goya Builder")
        self.set_default_size(820, 760)
        self.firmware = None
        self.proc = None
        outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        self.add(outer)
        hb = Gtk.HeaderBar(title="debian4goya Builder", subtitle="Galaxy Tab 3 Lite (SM-T110)", show_close_button=True)
        self.set_titlebar(hb)
        self.stack = Gtk.Stack(transition_type=Gtk.StackTransitionType.SLIDE_LEFT_RIGHT)
        outer.pack_start(self.stack, True, True, 0)
        love = Gtk.Label(margin_top=4, margin_bottom=6)
        love.set_markup('<small>made with love by as999(as999X) \u2764\ufe0f</small>')
        outer.pack_end(love, False, False, 0)
        self.stack.add_named(self.page_choices(), "choices")
        self.stack.add_named(self.page_log(), "log")

    # ------------------------------------------------------------------ choices
    def frame(self, title, child):
        f = Gtk.Frame(label=title)
        f.set_label_widget(self.bold(title))
        child.set_border_width(10)
        f.add(child)
        return f

    def bold(self, t):
        l = Gtk.Label(xalign=0)
        l.set_markup(f"<b>{GLib.markup_escape_text(t)}</b>")
        return l

    def page_choices(self):
        sw = Gtk.ScrolledWindow()
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=14, border_width=16)
        sw.add(box)

        # 1 firmware
        fb = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        info = Gtk.Label(xalign=0, wrap=True)
        info.set_markup(FIRMWARE_TEXT)
        fb.pack_start(info, False, False, 0)
        row = Gtk.Box(spacing=8)
        self.fw_label = Gtk.Label(label="No firmware chosen", xalign=0, ellipsize=Pango.EllipsizeMode.MIDDLE)
        b = Gtk.Button(label="Choose the P3110 firmware…")
        b.connect("clicked", self.choose_firmware)
        row.pack_start(b, False, False, 0)
        row.pack_start(self.fw_label, True, True, 0)
        fb.pack_start(row, False, False, 0)
        box.pack_start(self.frame("1. P3110 firmware (Android 4.0.4)", fb), False, False, 0)

        # 2 target
        tb = Gtk.Grid(column_spacing=10, row_spacing=8)
        self.r_card = Gtk.CheckButton(label="microSD card (everything on it is erased):")
        self.r_card.set_active(True)
        self.r_img = Gtk.CheckButton(label="Image file (to keep, or to write to a card later):")
        self.card_combo = Gtk.ComboBoxText()
        self.refresh_cards()
        rb = Gtk.Button.new_from_icon_name("view-refresh-symbolic", Gtk.IconSize.BUTTON)
        rb.connect("clicked", lambda *_: self.refresh_cards())
        self.img_entry = Gtk.Entry(text=os.path.expanduser("~/debian4goya.img"), hexpand=True)
        ib = Gtk.Button(label="…")
        ib.connect("clicked", self.choose_image)
        self.mirror = Gtk.Entry(text="http://deb.debian.org/debian", hexpand=True)
        self.rebuild = Gtk.CheckButton(label="Build the Debian base again (normally the base of the last build is reused: much faster)")
        self.backup = Gtk.CheckButton(label="If the card already has debian4goya: save its home folder and put it back")
        self.backup.set_active(True)
        tb.attach(self.r_card, 0, 0, 1, 1); tb.attach(self.card_combo, 1, 0, 1, 1); tb.attach(rb, 2, 0, 1, 1)
        tb.attach(self.backup, 0, 1, 3, 1)
        tb.attach(self.r_img, 0, 2, 1, 1); tb.attach(self.img_entry, 1, 2, 1, 1); tb.attach(ib, 2, 2, 1, 1)
        tb.attach(Gtk.Label(label="(the image gets the size of the system + 300 MB; it fills the whole card at the first start)", xalign=0), 1, 3, 2, 1)
        tb.attach(Gtk.Label(label="Debian mirror:", xalign=1), 0, 4, 1, 1); tb.attach(self.mirror, 1, 4, 2, 1)
        tb.attach(self.rebuild, 0, 5, 3, 1)
        box.pack_start(self.frame("2. Where", tb), False, False, 0)

        # 3 password
        pb = Gtk.Grid(column_spacing=10, row_spacing=8)
        self.pw1 = Gtk.Entry(visibility=False, hexpand=True); self.pw2 = Gtk.Entry(visibility=False, hexpand=True)
        pb.attach(Gtk.Label(label="Password of the user goya:", xalign=1), 0, 0, 1, 1); pb.attach(self.pw1, 1, 0, 1, 1)
        pb.attach(Gtk.Label(label="Again:", xalign=1), 0, 1, 1, 1); pb.attach(self.pw2, 1, 1, 1, 1)
        box.pack_start(self.frame("3. User", pb), False, False, 0)

        # 4 desktops
        db = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        tw = Gtk.CheckButton(label="TouchWiz Next (always installed)")
        tw.set_active(True); tw.set_sensitive(False)
        db.pack_start(tw, False, False, 0)
        db.pack_start(self.bold("Suggested (tested on this tablet)"), False, False, 4)
        self.desk_checks = {}
        for name, title, rec, note in DESKTOPS:
            if not rec:
                continue
            self.desk_checks[name] = c = Gtk.CheckButton(label=f"{title}  —  {note}")
            c.set_active(True)
            db.pack_start(c, False, False, 0)
        warn = Gtk.Label(xalign=0, wrap=True)
        warn.set_markup("<b>Other desktops</b>  <span foreground='#b45309'>heavy, with known problems, or not tested on this tablet</span>")
        db.pack_start(warn, False, False, 6)
        for name, title, rec, note in DESKTOPS:
            if rec or note.startswith("MOBILE"):
                continue
            self.desk_checks[name] = c = Gtk.CheckButton(label=f"{title}  —  {note}")
            db.pack_start(c, False, False, 0)
        mob = Gtk.Label(xalign=0, wrap=True)
        mob.set_markup("<b>Mobile desktops</b>  <span foreground='#b45309'>experimental, never tried on this tablet: they may not install or not start</span>")
        db.pack_start(mob, False, False, 6)
        for name, title, rec, note in DESKTOPS:
            if not note.startswith("MOBILE"):
                continue
            self.desk_checks[name] = c = Gtk.CheckButton(label=f"{title}  —  {note}")
            db.pack_start(c, False, False, 0)
        self.setup_screen = Gtk.CheckButton(label="First-boot setup screen (language, Wi-Fi, time zone, more desktops)")
        self.setup_screen.set_active(True)
        db.pack_start(self.setup_screen, False, False, 6)
        box.pack_start(self.frame("4. Desktops", db), False, False, 0)

        # 5 programs and parts
        ab = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        self.prog_checks = {}
        for name, title, on in PROGRAMS:
            self.prog_checks[name] = c = Gtk.CheckButton(label=title)
            c.set_active(on)
            ab.pack_start(c, False, False, 0)
        self.emus = Gtk.CheckButton(label="Game emulators (Game Hub; the PS1 emulator is built on your PC, about 20 minutes)")
        self.emus.set_active(True)
        ab.pack_start(self.emus, False, False, 0)
        box.pack_start(self.frame("5. Programs", ab), False, False, 0)

        go = Gtk.Button(label="Build Debian (debian4goya)")
        go.get_style_context().add_class("suggested-action")
        go.connect("clicked", self.start)
        box.pack_start(go, False, False, 6)
        return sw

    def refresh_cards(self):
        self.card_combo.remove_all()
        for dev, label in removable_disks():
            self.card_combo.append(dev, label)
        self.card_combo.set_active(0)

    def file_dialog(self, title, action, filters=None, name=None):
        d = Gtk.FileChooserDialog(title=title, parent=self, action=action)
        d.add_buttons("Cancel", Gtk.ResponseType.CANCEL, "Choose" if action != Gtk.FileChooserAction.SAVE else "Save", Gtk.ResponseType.OK)
        d.set_current_folder(os.path.expanduser("~/Downloads") if os.path.isdir(os.path.expanduser("~/Downloads")) else os.path.expanduser("~"))
        if name:
            d.set_current_name(name)
        for fname, pats in filters or []:
            f = Gtk.FileFilter(); f.set_name(fname)
            for p in pats:
                f.add_pattern(p)
            d.add_filter(f)
        r = d.run(); path = d.get_filename() if r == Gtk.ResponseType.OK else None
        d.destroy()
        return path

    def choose_firmware(self, *_):
        p = self.file_dialog("The GT-P3110 firmware (Android 4.0.4)", Gtk.FileChooserAction.OPEN,
                             [("P3110 firmware (*.zip, *.tar.md5, *.tar)", ["*.zip", "*.ZIP", "*.tar.md5", "*.tar"]), ("All files", ["*"])])
        if not p:
            return
        base = os.path.basename(p).lower()
        if "3110" not in base:
            if not self.ask("This file name does not mention P3110. debian4goya needs the GT-P3110 Android 4.0.4 firmware. Use it anyway?"):
                return
        self.firmware = p
        self.fw_label.set_text(p)

    def choose_image(self, *_):
        p = self.file_dialog("Save the image as", Gtk.FileChooserAction.SAVE, name="debian4goya.img")
        if p:
            self.img_entry.set_text(p); self.r_img.set_active(True)

    def say(self, msg, kind=Gtk.MessageType.INFO):
        d = Gtk.MessageDialog(parent=self, modal=True, message_type=kind, buttons=Gtk.ButtonsType.OK, text=msg)
        d.run(); d.destroy()

    def ask(self, msg):
        d = Gtk.MessageDialog(parent=self, modal=True, message_type=Gtk.MessageType.WARNING, buttons=Gtk.ButtonsType.YES_NO, text=msg)
        r = d.run(); d.destroy()
        return r == Gtk.ResponseType.YES

    # ------------------------------------------------------------------ run
    def page_log(self):
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8, border_width=12)
        self.status = Gtk.Label(xalign=0)
        self.status.set_markup("<b>Building…</b> (an hour or more; keep the PC on)")
        self.bar = Gtk.ProgressBar(show_text=True)
        self.view = Gtk.TextView(editable=False, monospace=True, wrap_mode=Gtk.WrapMode.CHAR)
        sw = Gtk.ScrolledWindow(vexpand=True); sw.add(self.view)
        self.stop_btn = Gtk.Button(label="Stop")
        self.stop_btn.connect("clicked", self.stop)
        box.pack_start(self.status, False, False, 0); box.pack_start(self.bar, False, False, 0)
        box.pack_start(sw, True, True, 0); box.pack_start(self.stop_btn, False, False, 0)
        return box

    def start(self, *_):
        if not os.path.isfile(SCRIPT):
            return self.say(f"{SCRIPT} is missing: keep this program next to debian4goya.sh.", Gtk.MessageType.ERROR)
        if not self.firmware:
            return self.say("Choose the GT-P3110 Android 4.0.4 firmware first (step 1).", Gtk.MessageType.ERROR)
        if not self.pw1.get_text() or self.pw1.get_text() != self.pw2.get_text():
            return self.say("The two passwords are empty or differ (step 3).", Gtk.MessageType.ERROR)
        desks = [n for n, c in self.desk_checks.items() if c.get_active()]
        progs = [n for n, c in self.prog_checks.items() if c.get_active()]
        if not self.r_card.get_active() and not self.r_img.get_active():
            return self.say("Choose where: the card, an image file, or both (step 2).", Gtk.MessageType.ERROR)
        where = []
        if self.r_card.get_active():
            dev = self.card_combo.get_active_id()
            if not dev:
                return self.say("No card found. Put the card in the reader and press the refresh button.", Gtk.MessageType.ERROR)
            if not self.ask(f"EVERYTHING on {dev} will be erased.\n\n{self.card_combo.get_active_text()}\n\nContinue?"):
                return
            where += ["--card", dev]
        if self.r_img.get_active():
            if not self.img_entry.get_text().strip():
                return self.say("Write the image file name (step 2).", Gtk.MessageType.ERROR)
            where += ["--image", self.img_entry.get_text().strip()]
        fd, pwf = tempfile.mkstemp(prefix="tabwiz-pw-"); os.write(fd, self.pw1.get_text().encode()); os.close(fd); os.chmod(pwf, 0o600)
        env = {
            "TABWIZ_PASS_FILE": pwf, "TABWIZ_YES": "1", "TABWIZ_BACKUP": "1" if self.backup.get_active() else "0",
            "TABWIZ_DESKTOPS": " ".join(desks), "TABWIZ_APPS": " ".join(progs),
            "TABWIZ_EMULATORS": "1" if self.emus.get_active() else "0",
            "TABWIZ_SETUP": "1" if self.setup_screen.get_active() else "0", "MIRROR": self.mirror.get_text().strip() or "http://deb.debian.org/debian", "TABWIZ_REBUILD": "1" if self.rebuild.get_active() else "0",
            "SUDO_USER": os.environ.get("USER", ""),
        }
        # a build that stopped: the window asks (the script has no keyboard when it runs from here)
        st = os.path.join(HERE, "work", "state")
        if os.path.isfile(os.path.join(st, "run.env")) and os.path.isfile(os.path.join(st, "parts.done")):
            last = open(os.path.join(st, "order")).read().split()[-1:] if os.path.isfile(os.path.join(st, "order")) else []
            env["DEBIAN4GOYA_RESUME"] = "1" if self.ask(
                f"The last build stopped (last step done: {last[0] if last else '?'}).\n\n"
                "Continue from where it stopped? (the image does not grow)\nNo = start again from nothing.") else "0"
        cmd = ["pkexec", "env"] + [f"{k}={v}" for k, v in env.items()] + ["bash", SCRIPT] + where + [self.firmware]
        self.stack.set_visible_child_name("log")
        self.append("$ " + " ".join(shlex.quote(c) for c in cmd if not c.startswith("TABWIZ_PASS")) + "\n")
        self.proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL, bufsize=0)
        GLib.io_add_watch(self.proc.stdout, GLib.PRIORITY_DEFAULT, GLib.IO_IN | GLib.IO_HUP, self.on_out)
        GLib.timeout_add(200, self.pulse)

    def append(self, t):
        b = self.view.get_buffer(); b.insert(b.get_end_iter(), t)
        self.view.scroll_to_iter(b.get_end_iter(), 0, False, 0, 0)

    def on_out(self, src, cond):
        data = os.read(src.fileno(), 65536) if cond & GLib.IO_IN else b""
        if data:
            t = data.decode(errors="replace"); self.append(t)
            for line in t.splitlines():
                if line.startswith("=== "):
                    self.bar.set_text(line[4:])
            return True
        rc = self.proc.wait(); self.proc = None
        self.bar.set_fraction(1.0)
        if rc == 0:
            self.status.set_markup("<b>Done.</b> Put the card in the tablet and start it: the setup screen comes first.")
        else:
            self.status.set_markup(f"<b><span foreground='#c0392b'>Stopped with an error ({rc}).</span></b> The last lines above say why.")
        self.stop_btn.set_label("Close"); self.stop_btn.disconnect_by_func(self.stop); self.stop_btn.connect("clicked", lambda *_: Gtk.main_quit())
        return False

    def pulse(self):
        if self.proc:
            self.bar.pulse(); return True
        return False

    def stop(self, *_):
        if self.proc and self.ask("Stop the build? The card will not be usable until you build again."):
            subprocess.run(["pkexec", "pkill", "-TERM", "-f", "debian4goya.sh"])


if __name__ == "__main__":
    signal.signal(signal.SIGINT, signal.SIG_DFL)
    w = Builder(); w.connect("destroy", Gtk.main_quit); w.show_all(); Gtk.main()
