package main

import (
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"
)

const sysUSB = "/sys/bus/usb/devices"

var errMonitorNotFound = errors.New("monitor not found")

type usbDevice struct {
	Port string // sysfs name, e.g. 3-2.1
	ID   string // vendor:product
	Kind string
	Name string
}

func sysRead(dir, attr string) string {
	b, _ := os.ReadFile(filepath.Join(dir, attr))
	return strings.TrimSpace(string(b))
}

// monitorHubDevices lists the USB devices attached to the monitor's built-in
// hub (Linux only). The hub is found as the parent of the monitor's control
// device, plus its SuperSpeed peer hub when the link runs at USB 3.
func monitorHubDevices() ([]usbDevice, error) {
	entries, err := os.ReadDir(sysUSB)
	if err != nil {
		return nil, fmt.Errorf("reading %s (Linux only): %w", sysUSB, err)
	}
	var names []string
	hub := ""
	for _, e := range entries {
		name := e.Name()
		if strings.Contains(name, ":") || strings.HasPrefix(name, "usb") {
			continue // interfaces and root hubs
		}
		names = append(names, name)
		dir := filepath.Join(sysUSB, name)
		if sysRead(dir, "idVendor") == fmt.Sprintf("%04x", vendorID) &&
			sysRead(dir, "idProduct") == fmt.Sprintf("%04x", productID) {
			if i := strings.LastIndex(name, "."); i > 0 {
				hub = name[:i]
			}
		}
	}
	if hub == "" {
		return nil, errMonitorNotFound
	}
	hubs := []string{hub}
	if peer, err := filepath.EvalSymlinks(filepath.Join(sysUSB, hub, "port", "peer", "device")); err == nil {
		hubs = append(hubs, filepath.Base(peer))
	}

	var devs []usbDevice
	for _, name := range names {
		if !underAny(name, hubs) {
			continue
		}
		dir := filepath.Join(sysUSB, name)
		id := sysRead(dir, "idVendor") + ":" + sysRead(dir, "idProduct")
		if sysRead(dir, "bDeviceClass") == "09" || id == fmt.Sprintf("%04x:%04x", vendorID, productID) {
			continue // hubs and the monitor's own control device
		}
		n := sysRead(dir, "product")
		if n == "" {
			n = strings.TrimSpace(sysRead(dir, "manufacturer") + " " + id)
		}
		devs = append(devs, usbDevice{Port: name, ID: id, Kind: deviceKind(dir, name), Name: n})
	}
	return devs, nil
}

func underAny(name string, hubs []string) bool {
	for _, h := range hubs {
		if strings.HasPrefix(name, h+".") {
			return true
		}
	}
	return false
}

// deviceKind guesses a device type from its interface classes.
func deviceKind(dir, name string) string {
	ifaces, _ := filepath.Glob(filepath.Join(dir, name+":*"))
	has := map[string]bool{}
	for _, i := range ifaces {
		c := sysRead(i, "bInterfaceClass")
		has[c] = true
		if c == "03" && sysRead(i, "bInterfaceSubClass") == "01" {
			has["kbd"] = has["kbd"] || sysRead(i, "bInterfaceProtocol") == "01"
			has["mouse"] = has["mouse"] || sysRead(i, "bInterfaceProtocol") == "02"
		}
	}
	switch {
	case has["0e"]:
		return "camera"
	case has["01"]:
		return "audio"
	case has["08"]:
		return "storage"
	case has["kbd"]:
		return "keyboard"
	case has["mouse"]:
		return "mouse"
	case has["e0"]:
		return "wireless"
	case has["02"] || has["0a"]:
		return "network"
	case has["07"]:
		return "printer"
	case has["03"]:
		return "input"
	}
	return "device"
}

// printHubDevices prints one "usb=<kind>\t<name>\t<id>\t<port>" line per device.
func printHubDevices() {
	devs, err := monitorHubDevices()
	if errors.Is(err, errMonitorNotFound) {
		fmt.Fprintln(os.Stderr, "Monitor not found (USB not connected to this computer?)")
		os.Exit(exitNotFound)
	}
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	for _, d := range devs {
		fmt.Printf("usb=%s\t%s\t%s\t%s\n", d.Kind, d.Name, d.ID, d.Port)
	}
}
