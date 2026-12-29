class_name JobProgress
extends RefCounted
## Progress and cancellation of a background job, shared between the thread doing the work
## and the thread watching it. Every method is safe from any thread.

var _mutex := Mutex.new()
var _ratio: float = 0.0
var _cancelled: bool = false


## Asks the job to stop at its next check.
func cancel() -> void:
	_mutex.lock()
	_cancelled = true
	_mutex.unlock()


## Returns true once [method cancel] was called.
func is_cancelled() -> bool:
	_mutex.lock()
	var result: bool = _cancelled
	_mutex.unlock()
	return result


## Records how much is done (0–1). Returns false if the job should stop.
func report(ratio: float) -> bool:
	_mutex.lock()
	_ratio = ratio
	var result: bool = not _cancelled
	_mutex.unlock()
	return result


## Returns how much is done (0–1).
func ratio() -> float:
	_mutex.lock()
	var result: float = _ratio
	_mutex.unlock()
	return result
