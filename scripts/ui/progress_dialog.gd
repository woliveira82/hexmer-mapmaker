class_name ProgressDialog
extends AcceptDialog
## Modal window for a background job: a message, a progress bar and a Cancel button. It only
## reports [signal cancel_requested]; the owner stops the job and calls [method close].

## Emitted once when the user presses Cancel, Escape or the window's close button.
signal cancel_requested

const BAR_WIDTH: float = 320.0

var _label: Label
var _bar: ProgressBar
var _is_open: bool = false
var _is_cancelling: bool = false


func _init() -> void:
	visible = false
	ok_button_text = "Cancel"
	dialog_hide_on_ok = false
	var box := VBoxContainer.new()
	add_child(box)
	_label = Label.new()
	box.add_child(_label)
	_bar = ProgressBar.new()
	_bar.max_value = 1.0
	_bar.step = 0.0
	_bar.custom_minimum_size.x = BAR_WIDTH
	box.add_child(_bar)
	confirmed.connect(_request_cancel)
	canceled.connect(_on_closed_by_user)


## Shows the window with an empty bar.
func open(window_title: String, message: String) -> void:
	title = window_title
	_label.text = message
	_bar.indeterminate = false
	_bar.value = 0.0
	_is_open = true
	_is_cancelling = false
	get_ok_button().disabled = false
	popup_centered()


## Sets the bar to [param ratio] (0–1).
func show_progress(ratio: float) -> void:
	_bar.value = ratio


## Shows [param message] and a bar without a value, for a step of unknown length.
func show_busy(message: String) -> void:
	if _bar.indeterminate:
		return
	_bar.indeterminate = true
	if not _is_cancelling:
		_label.text = message


## Hides the window: the job has ended.
func close() -> void:
	_is_open = false
	hide()


func _request_cancel() -> void:
	if _is_cancelling:
		return
	_is_cancelling = true
	_label.text = "Cancelling…"
	get_ok_button().disabled = true
	cancel_requested.emit()


## Escape and the close button hide the window by themselves; keep it up until the job ends.
func _on_closed_by_user() -> void:
	_request_cancel()
	_reopen.call_deferred()


func _reopen() -> void:
	if _is_open and not visible:
		popup_centered()
