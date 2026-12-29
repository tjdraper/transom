package command

import (
	"context"
	"errors"
	"fmt"
	"net"
	"net/netip"
	"strings"

	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// ordinaryPort is the runner's own, unless the person chooses another.
const ordinaryPort = 4600

// Listening describes the addresses the runner listens on, and the ones it could.
func (c Command) Listening(ctx context.Context) (string, error) {
	var status protocol.Status
	if err := c.ask(ctx, "runner/status", protocol.Empty{}, &status); err != nil {
		return "", err
	}
	text := describeListeners(status.Listeners)
	if here := addressesHere(); len(here) > 0 {
		text += "This computer's addresses: " + strings.Join(here, ", ") + "\n"
	}
	return text, nil
}

// Listen replaces the addresses the runner listens on. With none, only this computer can reach it.
func (c Command) Listen(ctx context.Context, texts []string) (string, error) {
	addresses := make([]string, 0, len(texts))
	for _, text := range texts {
		address, err := withPort(text)
		if err != nil {
			return "", err
		}
		addresses = append(addresses, address)
	}
	params := protocol.SetListeners{Addresses: addresses, ByPerson: c.Terminal.IsInteractive()}
	var done protocol.Empty
	if err := c.ask(ctx, "runner/setListeners", params, &done); err != nil {
		return "", explained(err)
	}
	var status protocol.Status
	if err := c.ask(ctx, "runner/status", protocol.Empty{}, &status); err != nil {
		return "", err
	}
	return describeListeners(status.Listeners), nil
}

func withPort(text string) (string, error) {
	if address, err := netip.ParseAddrPort(text); err == nil {
		return address.String(), nil
	}
	address, err := netip.ParseAddr(text)
	if err != nil {
		return "", errors.New("give an IP address, such as 100.64.0.2, with a port if it isn't " + fmt.Sprint(ordinaryPort))
	}
	return netip.AddrPortFrom(address, ordinaryPort).String(), nil
}

// addressesHere are the ones another computer could reach.
func addressesHere() []string {
	found, err := net.InterfaceAddrs()
	if err != nil {
		return nil
	}
	var here []string
	for _, address := range found {
		if prefix, err := netip.ParsePrefix(address.String()); err == nil && prefix.Addr().IsGlobalUnicast() {
			here = append(here, prefix.Addr().String())
		}
	}
	return here
}
