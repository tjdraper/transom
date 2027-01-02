package service

// HowToStart tells someone whose runner isn't running what to do.
const HowToStart = "Start it with `transom runner install`"

// AppUpdates tells someone how to update the runner where an app brings it, and is empty elsewhere.
const AppUpdates = ""

// Platform is what the protocol calls this computer's system.
const Platform = "linux"

const (
	dataFolder    = ".local/state/transom/runner"
	commandFolder = ".local/state/transom/command"
)
