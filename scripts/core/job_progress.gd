class_name JobProgress
extends RefCounted
## Progress and cancellation of a background job, shared between the thread doing the work
## and the thread watching it. Every method is safe from any thread.

var _mutex := Mutex.new()
var _ratio: float = 0.0
var _cancelled: bool = false
var _finished: bool = false


## Asks the job to stop at its next check. No effect after [method finish].
func cancel() -> void:
	_mutex.lock()
	_cancelled = not _finished
	_mutex.unlock()


## Returns true once [method cancel] was called.
func is_cancelled() -> bool:
	_mutex.lock()
	var result: bool = _cancelled
	_mutex.unlock()
	return result


## Decides between cancelling and finishing, for jobs with a last step that must not be
## interrupted: returns false if cancelled, else rules out a later [method cancel].
func finish() -> bool:
	_mutex.lock()
	_finished = not _cancelled
	var result: bool = _finished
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
