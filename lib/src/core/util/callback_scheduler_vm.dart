// No animation frames outside the browser: the timer half of
// `scheduleCallbackWithRafRace` runs alone.

/// Requests an animation frame running [callback]; returns a function
/// cancelling it, or null when the platform has no animation frames.
void Function()? requestFrame(void Function() callback) => null;
