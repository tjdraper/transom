package service

// HowToStart tells someone whose runner isn't running what to do.
const HowToStart = "Open Transom and turn it on there"

// AppUpdates tells someone how to update the runner where an app brings it, and is empty elsewhere.
const AppUpdates = "on a Mac, the app brings the runner with it. Choose Check for Updates… in its menu"

// Platform is what the protocol calls this computer's system.
const Platform = "macOS"

const (
	dataFolder    = "Library/Application Support/Transom/Runner"
	commandFolder = "Library/Application Support/Transom/Command"
)
