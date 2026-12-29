package command

import (
	"context"
	"errors"
	"fmt"
	"strings"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// Devices describes the devices paired with this computer's runner.
func (c Command) Devices(ctx context.Context) (string, error) {
	devices, err := c.devices(ctx)
	if err != nil {
		return "", err
	}
	if len(devices) == 0 {
		return "No device is paired.\n", nil
	}
	var text strings.Builder
	for _, device := range devices {
		_, _ = fmt.Fprintf(&text, "%s  %s  %s  last seen %s\n", plain(device.DeviceID), plain(device.Name), plain(device.Platform),
			device.LastSeenAt.Local().Format("2006-01-02 15:04"))
	}
	return text.String(), nil
}

// Revoke takes a device's access away, by its ID or its name.
func (c Command) Revoke(ctx context.Context, named string) (string, error) {
	devices, err := c.devices(ctx)
	if err != nil {
		return "", err
	}
	var found []protocol.Device
	for _, device := range devices {
		if device.DeviceID == named {
			found = []protocol.Device{device}
			break
		}
		if strings.EqualFold(device.Name, named) {
			found = append(found, device)
		}
	}
	switch len(found) {
	case 0:
		return "", errors.New("no paired device has that name. `transom devices` lists them")
	case 1:
	default:
		return "", errors.New("more than one device has that name. Give its ID, which `transom devices` lists")
	}
	var done protocol.Empty
	if err := c.ask(ctx, "devices/revoke", protocol.RevokeDevice{DeviceID: found[0].DeviceID}, &done); err != nil {
		return "", err
	}
	return fmt.Sprintf("%s can't connect any more.\n", plain(found[0].Name)), nil
}

func (c Command) devices(ctx context.Context) ([]protocol.Device, error) {
	var list protocol.DeviceList
	err := c.ask(ctx, "devices/list", protocol.Empty{}, &list)
	return list.Devices, err
}
