package main

import (
	"bytes"
	"encoding/binary"
	"encoding/hex"
	"flag"
	"fmt"
	"log"
	"os"
	"path/filepath"
	"strings"
	"syscall"
	"time"

	"github.com/sstallion/go-hid"
)

func checksum(msg []byte) byte {
	var checksumLower uint8 = 0x6
	for _, b := range msg {
		checksumLower ^= b
	}
	checksumLower &= 0xf
	return checksumLower + (msg[len(msg)-1]^0xc0)&0xf0
}

type Property struct {
	Name        string
	Description string
	Min         uint16
	Max         uint16
	Value       uint16
}

func main() {
	properties := []Property{
		{
			Name:  "brightness",
			Min:   0,
			Max:   100,
			Value: 0x10,
		},
		{
			Name:  "contrast",
			Min:   0,
			Max:   100,
			Value: 0x12,
		},
		{
			Name:  "sharpness",
			Min:   0,
			Max:   10,
			Value: 0x87,
		},
		{
			Name:  "volume",
			Min:   0,
			Max:   100,
			Value: 0x62,
		},
		{
			Name:        "input",
			Description: "Video input source (VCP 0x60). M32Q: 16 is USB-C; probably 15 DP, 17 HDMI-1, 18 HDMI-2",
			Min:         0,
			Max:         0xff,
			Value:       0x60,
		},
		{
			Name:        "low-blue-light",
			Description: "Blue light reduction. 0 means no reduction.",
			Min:         0,
			Max:         10,
			Value:       0xe00b,
		},
		{
			Name:        "kvm-switch",
			Description: "Switch KVM to device 0 (USB-C) or 1 (USB-B). The monitor only knows a toggle, so this reads the current device first",
			Min:         0,
			Max:         1,
			Value:       0xe069,
		},
		{
			Name:        "colour-mode",
			Description: "0 is cool, 1 is normal, 2 is warm, 3 is user-defined.",
			Min:         0,
			Max:         3,
			Value:       0xe003,
		},
		{
			Name:        "count",
			Description: "Set counter to specific value",
			Min:         0,
			Max:         99,
			Value:       0xe02a,
		},
		{
			Name:        "counter",
			Description: "1 to show gaming counter on screen, 0 to hide it",
			Min:         0,
			Max:         1,
			Value:       0xe028,
		},
		{
			Name:        "crosshair",
			Description: "0 is off, 1-4 switches between crosshairs",
			Min:         0,
			Max:         4,
			Value:       0xe037,
		},
		{
			Name:        "refresh",
			Description: "0 is off, 1 shows refresh rate on screen",
			Min:         0,
			Max:         1,
			Value:       0xe022,
		},
		{
			Name:        "rgb-red",
			Description: "Red value -- only works if colour-mode is set to 3",
			Min:         0,
			Max:         100,
			Value:       0xe004,
		},
		{
			Name:        "rgb-green",
			Description: "Green value -- only works if colour-mode is set to 3",
			Min:         0,
			Max:         100,
			Value:       0xe005,
		},
		{
			Name:        "rgb-blue",
			Description: "Blue value -- only works if colour-mode is set to 3",
			Min:         0,
			Max:         100,
			Value:       0xe006,
		},
		{
			Name:        "timer",
			Description: "0 is off, 1 starts the timer, 2 starts countdown",
			Min:         0,
			Max:         2,
			Value:       0xe023,
		},
		{
			Name:        "timer-location",
			Description: "1st byte can be 0 (left) or 1 (right), 2nd -- 0 (top), 1 (center) or 2 (bottom)",
			Min:         0x0000,
			Max:         0x0102,
			Value:       0xe02b,
		},
		{
			Name:        "timer-pause",
			Description: "0 is pause, 1 resume",
			Min:         0,
			Max:         1,
			Value:       0xe027,
		},
		{
			Name:        "timer-set",
			Description: "First byte - minutes, 2nd byte - seconds",
			Min:         0,
			Max:         0x633c,
			Value:       0xe026,
		},
	}

	propMap := make(map[string]Property)
	propHelp := []string{}
	for _, p := range properties {
		propMap[p.Name] = p
		propText := fmt.Sprintf("\t%s (%d-%d)", p.Name, p.Min, p.Max)
		if p.Description != "" {
			propText = propText + "\n\t\t" + p.Description
		}
		propHelp = append(propHelp, propText)
	}

	prop := flag.String("prop", "", "Property to set. Available properties: \n"+strings.Join(propHelp, "\n"))
	propNum := flag.Uint("propNum", 0, "Property number to set instead of -prop")
	val := flag.Int("val", -1, "Value to set property to")
	get := flag.String("get", "", "Comma-separated properties to read; prints name=value lines")
	usb := flag.Bool("usb", false, "List USB devices attached to the monitor's hub (Linux); combinable with -get")
	dryrun := flag.Bool("n", false, "Dry run: test commands and print instead")
	flag.BoolVar(&verbose, "v", false, "Verbose: log debug info to stderr and ~/.local/state/gbmonctl/debug.log")

	log.SetFlags(log.LstdFlags | log.Lshortfile)
	flag.Parse()
	if verbose {
		setupDebug()
	}

	errExit := func(str string) {
		fmt.Printf("ERROR: %s\n\n", str)
		flag.Usage()
		os.Exit(1)
	}

	if *usb && *get == "" {
		if *prop != "" || *propNum != 0 || *val != -1 {
			errExit("-usb cannot be combined with -prop, -propNum or -val")
		}
		printHubDevices()
		return
	}

	if *get != "" {
		if *prop != "" || *propNum != 0 || *val != -1 {
			errExit("-get cannot be combined with -prop, -propNum or -val")
		}
		var toRead []Property
		for _, name := range strings.Split(*get, ",") {
			found, ok := propMap[strings.TrimSpace(name)]
			if !ok {
				errExit(fmt.Sprintf("Unknown property: %s", name))
			}
			toRead = append(toRead, found)
		}
		dev := openDevice()
		defer dev.Close()
		for _, p := range toRead {
			cur, err := readProperty(dev, p.Value)
			if err != nil {
				log.Fatalf("reading %s: %v", p.Name, err)
			}
			fmt.Printf("%s=%d\n", p.Name, cur)
		}
		if *usb {
			printHubDevices()
		}
		return
	}

	if *prop == "" && *propNum == 0 {
		errExit("-prop, -propNum or -get is required")
	}

	if *val == -1 {
		errExit("-val is required")
	}

	if *propNum != 0 && *prop != "" {
		errExit("Specify only one of -prop or -propNum")
	}

	var prop16 uint16

	if *propNum == 0 {
		found, ok := propMap[*prop]
		if !ok {
			errExit(fmt.Sprintf("Unknown property: %s", *prop))
		}
		if *val > int(found.Max) || *val < int(found.Min) {
			errExit(fmt.Sprintf("Value %d for property %s is not within range: %d-%d", *val, found.Name, found.Min, found.Max))
		}
		prop16 = found.Value
	} else {
		prop16 = uint16(*propNum)
	}

	// Writing 1 to the KVM property toggles between the devices, 0 does nothing.
	kvm := *propNum == 0 && prop16 == kvmSwitch
	sendVal := uint16(*val)
	if kvm {
		sendVal = 1
	}
	msg := binary.BigEndian.AppendUint16(vcpBytes(prop16), sendVal)
	buf := ddcPacket(writeHeader, ddcWrite, msg)

	if *dryrun {
		log.Println("Would have sent:\n" + hex.Dump(buf))
		return
	}

	dev := openDevice()
	defer dev.Close()
	if kvm {
		cur, err := readProperty(dev, prop16)
		if err != nil {
			log.Fatalf("reading current KVM device: %v", err)
		}
		if int(cur) == *val {
			dbg("KVM already on device %d, nothing to do", cur)
			log.Printf("KVM already on device %d.", cur)
			return
		}
		dbg("KVM on device %d, toggling to %d", cur, *val)
	} else if verbose {
		cur, err := readProperty(dev, prop16)
		dbg("before write: property 0x%x reads %d (err: %v)", prop16, cur, err)
	}
	dbg("write: %s", packetSummary(buf))
	n, err := dev.Write(buf)
	dbg("write returned n=%d err=%v", n, err)
	if err != nil {
		log.Fatal(err)
	}
	log.Print("Property set.")
	checkAfterWrite(dev, prop16)
}

const (
	vendorID  = 0x0bda
	productID = 0x1100

	kvmSwitch = 0xe069

	ddcRead  = 0x01
	ddcWrite = 0x03

	// Exit code when the monitor's HID device is not visible, e.g. because
	// the KVM routes USB to another computer.
	exitNotFound = 3
)

// Bytes 0x00-0x0a of an output report, as captured from OSD Sidekick.
var (
	writeHeader = []byte{0x40, 0xc6, 0, 0, 0, 0, 0x20, 0, 0x6e, 0, 0x80}
	readHeader  = []byte{0x40, 0xc6, 0, 0, 0, 0, 0x24, 0, 0x6e, 0, 0x80}
	// Asks the bridge to fetch the DDC/CI reply into the next input report.
	fetchHeader = []byte{0x40, 0xd6, 0x51, 0, 0, 0, 0x24, 0, 0x6e, 0x01, 0x80}
)

// lockDevice serialises access between concurrent gbmonctl processes (tray
// widget polling, shortcuts, sliders): a read is several HID reports and must
// not interleave with another command. The lock is released on exit.
func lockDevice() {
	dir := os.Getenv("XDG_RUNTIME_DIR")
	if dir == "" {
		dir = os.TempDir()
	}
	f, err := os.OpenFile(filepath.Join(dir, "gbmonctl.lock"), os.O_CREATE|os.O_RDWR, 0o600)
	if err != nil {
		log.Fatal(err)
	}
	if err := syscall.Flock(int(f.Fd()), syscall.LOCK_EX); err != nil {
		log.Fatal(err)
	}
}

func openDevice() *hid.Device {
	t := time.Now()
	lockDevice()
	dbg("lock acquired after %v", time.Since(t).Round(time.Millisecond))
	if err := hid.Init(); err != nil {
		log.Fatal(err)
	}
	logDevices()
	found := false
	hid.Enumerate(vendorID, productID, func(*hid.DeviceInfo) error {
		found = true
		return nil
	})
	if !found {
		dbg("exit %d: monitor not found", exitNotFound)
		fmt.Fprintln(os.Stderr, "Monitor not found (USB not connected to this computer?)")
		os.Exit(exitNotFound)
	}
	dev, err := hid.OpenFirst(vendorID, productID)
	if err != nil {
		log.Fatalf("opening monitor HID device: %v (missing udev rule / no permission?)", err)
	}
	return dev
}

func vcpBytes(code uint16) []byte {
	if code > 0xff {
		return binary.BigEndian.AppendUint16(nil, code)
	}
	return []byte{byte(code)}
}

// ddcPacket builds a 192-byte output report (plus leading report ID 0). A DDC/CI
// message (0x51, 0x80|length, opcode, data...) goes at offset 0x40 if op != 0.
func ddcPacket(header []byte, op byte, data []byte) []byte {
	buf := make([]byte, 193)
	copy(buf[1:], header)
	if op != 0 {
		msg := append([]byte{0x51, byte(0x81 + len(data)), op}, data...)
		// OSD Sidekick appends the XOR of the message as a checksum.
		var sum byte
		for _, b := range msg {
			sum ^= b
		}
		copy(buf[1+0x40:], append(msg, sum))
	}
	return buf
}

// readProperty sends a DDC/CI "Get VCP Feature" request and returns the
// current value from the reply (0x6e, 0x88, 0x02, result, vcp..., max, cur).
func readProperty(dev *hid.Device, code uint16) (uint16, error) {
	vcp := vcpBytes(code)
	for _, pkt := range [][]byte{ddcPacket(readHeader, ddcRead, vcp), ddcPacket(fetchHeader, 0, nil)} {
		dbg("read 0x%x: write %s", code, packetSummary(pkt))
		if _, err := dev.Write(pkt); err != nil {
			return 0, err
		}
		time.Sleep(50 * time.Millisecond)
	}
	buf := make([]byte, 193)
	n, err := dev.GetInputReport(buf)
	if err != nil {
		return 0, err
	}
	dbg("read 0x%x: reply n=%d [% x]", code, n, buf[:min(n, 16)])
	// buf[0] is the report ID
	if n < 4 || buf[1] != 0x6e || buf[3] != 0x02 {
		return 0, fmt.Errorf("unexpected reply: % x", buf[:min(n, 16)])
	}
	l := int(buf[2] & 0x7f)
	payload := buf[3 : 3+l]
	if 3+l > n || l < 2+len(vcp)+4 || !bytes.Equal(payload[2:2+len(vcp)], vcp) {
		return 0, fmt.Errorf("unexpected reply: % x", buf[:min(n, 16)])
	}
	if payload[1] != 0 {
		return 0, fmt.Errorf("property 0x%x not supported by monitor", code)
	}
	return binary.BigEndian.Uint16(payload[l-2:]), nil
}
