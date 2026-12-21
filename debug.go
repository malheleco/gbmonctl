package main

import (
	"encoding/hex"
	"fmt"
	"io"
	"log"
	"os"
	"path/filepath"
	"strings"
	"time"

	"github.com/sstallion/go-hid"
)

var verbose bool

// setupDebug sends log output to stderr and appends it to
// $XDG_STATE_HOME/gbmonctl/debug.log, so runs started by the tray widget or a
// global shortcut can be inspected later.
func setupDebug() {
	dir := os.Getenv("XDG_STATE_HOME")
	if dir == "" {
		dir = filepath.Join(os.Getenv("HOME"), ".local", "state")
	}
	dir = filepath.Join(dir, "gbmonctl")
	var out io.Writer = os.Stderr
	if err := os.MkdirAll(dir, 0o700); err == nil {
		if f, err := os.OpenFile(filepath.Join(dir, "debug.log"), os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0o600); err == nil {
			out = io.MultiWriter(os.Stderr, f)
		}
	}
	log.SetOutput(out)
	log.SetFlags(log.Ldate | log.Lmicroseconds | log.Lshortfile)
	host, _ := os.Hostname()
	log.SetPrefix(fmt.Sprintf("[%s %d] ", host, os.Getpid()))
	dbg("start: %s (uid %d)", strings.Join(os.Args, " "), os.Getuid())
}

func dbg(format string, args ...any) {
	if verbose {
		log.Output(2, fmt.Sprintf(format, args...))
	}
}

// packetSummary shows the header and DDC/CI part of an output report.
func packetSummary(buf []byte) string {
	if len(buf) < 1+0x48 {
		return hex.EncodeToString(buf)
	}
	return fmt.Sprintf("hdr[% x] ddc[% x]", buf[1:1+0x0b], buf[1+0x40:1+0x48])
}

func logDevices() {
	if !verbose {
		return
	}
	n := 0
	hid.Enumerate(vendorID, productID, func(d *hid.DeviceInfo) error {
		n++
		st := ""
		if fi, err := os.Stat(d.Path); err == nil {
			st = fi.Mode().String()
		}
		dbg("hid device: path=%s %s if=%d usage=%04x:%04x mfr=%q product=%q release=%04x",
			d.Path, st, d.InterfaceNbr, d.UsagePage, d.Usage, d.MfrStr, d.ProductStr, d.ReleaseNbr)
		return nil
	})
	dbg("%d hid device(s) with %04x:%04x", n, vendorID, productID)
}

// checkAfterWrite reports whether the monitor's HID device is still visible a
// moment after a write and, if so, what the property reads now. After a
// successful KVM switch the device is expected to disappear.
func checkAfterWrite(dev *hid.Device, code uint16) {
	if !verbose {
		return
	}
	time.Sleep(time.Second)
	still := false
	hid.Enumerate(vendorID, productID, func(*hid.DeviceInfo) error {
		still = true
		return nil
	})
	if !still {
		dbg("after write: monitor HID device gone (expected after a KVM switch)")
		return
	}
	v, err := readProperty(dev, code)
	dbg("after write: device still present, property 0x%x reads %d (err: %v)", code, v, err)
}
