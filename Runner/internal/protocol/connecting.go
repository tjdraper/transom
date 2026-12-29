package protocol

import "time"

// ClientInfo says what's connecting.
type ClientInfo struct {
	Kind     string `json:"kind"`
	Version  string `json:"version"`
	Platform string `json:"platform"`
}

// RunnerInfo is what a runner says of itself once a connection has signed in.
type RunnerInfo struct {
	Name     string `json:"name"`
	Version  string `json:"version"`
	Platform string `json:"platform"`
}

// Hello is the first message on a connection.
type Hello struct {
	Protocol    Versions   `json:"protocol"`
	Features    []string   `json:"features"`
	Client      ClientInfo `json:"client"`
	Interactive bool       `json:"interactive"`
}

// HelloResult has a nonce to sign in with, or the runner when there's no need to.
type HelloResult struct {
	Protocol Versions    `json:"protocol"`
	Features []string    `json:"features"`
	SignedIn bool        `json:"signedIn"`
	Nonce    string      `json:"nonce,omitempty"`
	Runner   *RunnerInfo `json:"runner,omitempty"`
}

// SignIn proves which device is connecting.
type SignIn struct {
	DeviceID  string `json:"deviceId"`
	Signature string `json:"signature"`
}

// SignInResult is the answer to a good signature.
type SignInResult struct {
	Runner RunnerInfo `json:"runner"`
}

// Cancel stops a request.
type Cancel struct {
	ID int64 `json:"id"`
}

// Closing comes just before the runner closes a connection.
type Closing struct {
	Reason string `json:"reason"`
}

// Presence proves that a person is at the runner's computer.
type Presence struct {
	Kind     string `json:"kind"`
	Password string `json:"password,omitempty"`
}

// OpenPairing opens a pairing window.
type OpenPairing struct {
	Presence Presence `json:"presence"`
	ByPerson bool     `json:"byPerson"`
}

// IsByPerson reports whether someone chose it.
func (o OpenPairing) IsByPerson() bool { return o.ByPerson }

// OpenPairingResult has the code to show.
type OpenPairingResult struct {
	PairingID string    `json:"pairingId"`
	Code      string    `json:"code"`
	ExpiresAt time.Time `json:"expiresAt"`
}

// ClosePairing closes a pairing window.
type ClosePairing struct {
	PairingID string `json:"pairingId"`
}

// SetPairingPassword changes the pairing password.
type SetPairingPassword struct {
	Old string `json:"old"`
	New string `json:"new"`
}

// NewDevice is what a device says of itself when it pairs.
type NewDevice struct {
	Name     string `json:"name"`
	Kind     string `json:"kind"`
	Platform string `json:"platform"`
}

// Pair pairs the device that sends it.
type Pair struct {
	Token     string    `json:"token"`
	Device    NewDevice `json:"device"`
	PublicKey string    `json:"publicKey"`
}

// PairResult has the ID to sign in with.
type PairResult struct {
	DeviceID string `json:"deviceId"`
}

// Device is a paired device.
type Device struct {
	DeviceID   string    `json:"deviceId"`
	Name       string    `json:"name"`
	Kind       string    `json:"kind"`
	Platform   string    `json:"platform"`
	PairedAt   time.Time `json:"pairedAt"`
	LastSeenAt time.Time `json:"lastSeenAt"`
	Current    bool      `json:"current"`
}

// PairingCompleted tells whoever opened the window which device paired.
type PairingCompleted struct {
	PairingID string `json:"pairingId"`
	Device    Device `json:"device"`
}

// DeviceList is every paired device.
type DeviceList struct {
	Devices []Device `json:"devices"`
}

// RevokeDevice takes a device's access away.
type RevokeDevice struct {
	DeviceID string `json:"deviceId"`
}

// Listener is an address the runner listens on.
type Listener struct {
	Address string `json:"address"`
	State   string `json:"state"`
	Reason  string `json:"reason,omitempty"`
}

// Status is how the runner is set up.
type Status struct {
	Runner    RunnerInfo `json:"runner"`
	KeyHash   string     `json:"keyHash"`
	Home      string     `json:"home"`
	Presence  string     `json:"presence"`
	Listeners []Listener `json:"listeners"`
	HasTrash  bool       `json:"hasTrash"`
}

// SetListeners replaces the addresses the runner listens on.
type SetListeners struct {
	Addresses []string `json:"addresses"`
	ByPerson  bool     `json:"byPerson"`
}

// IsByPerson reports whether someone chose it.
func (s SetListeners) IsByPerson() bool { return s.ByPerson }
