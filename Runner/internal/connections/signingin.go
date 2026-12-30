package connections

import (
	"encoding/base64"

	"github.com/tjdraper/transom/Runner/internal/devices"
	"github.com/tjdraper/transom/Runner/internal/protocol"
)

// takeBeforeSigningIn is everything a stranger on the network can reach. It takes one request at a
// time, and reads the parameters of only these.
func (c *connection) takeBeforeSigningIn(envelope protocol.Envelope) bool {
	if envelope.ID == nil {
		return true
	}
	id := *envelope.ID
	switch envelope.Method {
	case "health":
		c.answer(id, protocol.Empty{}, nil)
	case "auth/signIn":
		return c.signIn(id, envelope)
	case "pairing/pair":
		result, refusal := c.pair(envelope)
		c.answer(id, result, refusal)
		return refusal == nil || refusal.Code != protocol.CodeRateLimited
	default:
		c.answer(id, nil, protocol.Unauthenticated())
	}
	return true
}

// signIn closes the connection after a failure, since its nonce works once.
func (c *connection) signIn(id int64, envelope protocol.Envelope) bool {
	params, refusal := readParams(envelope)
	if refusal != nil {
		c.answer(id, nil, refusal)
		return false
	}
	asked, ok := params.(*protocol.SignIn)
	if !ok {
		c.answer(id, nil, protocol.Failed())
		return false
	}
	// One that isn't base64 is a wrong signature like any other.
	signature, _ := base64.StdEncoding.DecodeString(asked.Signature)
	device, refusal := c.server.gate.SignIn(c.visit.address, c.server.keyHash(), c.visit.nonce, asked.DeviceID, signature)
	if refusal == nil && !c.server.admit(c, device) {
		refusal = protocol.SignInFailed()
	}
	if refusal != nil {
		c.server.Log.Warn("refused a device that tried to sign in", "reason", refusal.Code.String())
		c.answer(id, nil, refusal)
		return false
	}
	c.server.visitors.leave(c.visit)
	c.outbox.allow(c.server.waitingAtMost)
	c.documents = c.server.Documents.NewClient(device.Name, false, c.notify)
	c.answer(id, protocol.SignInResult{Runner: c.server.Runner}, nil)
	c.signedIn.Store(true)
	c.server.Devices.Seen(device.ID)
	c.server.Log.Info("a device signed in", "kind", knownKind(device.Kind))
	c.hearQuestions()
	return true
}

// admit says whose connection it is, and then looks again for the device. Revoking does the two the
// other way around, so one that's revoked as it signs in is always caught by one or the other.
func (s *Server) admit(client *connection, device devices.Device) bool {
	s.mu.Lock()
	client.visit.device = device.ID
	s.mu.Unlock()
	_, isPaired := s.Devices.Find(device.ID)
	return isPaired
}
