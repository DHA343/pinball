@tool
extends RefCounted

const CAPTURE: String = "debug_dock"
const GET_STATE: String = "get_state"
const STATE: String = "state"
const RESET: String = "reset"


static func message(command: String) -> String:
	return CAPTURE + ":" + command
