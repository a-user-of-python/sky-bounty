// Sky Bounty Xbox UWP host: native Windows.Gaming.Input polling -> __nativePadState
// Does NOT rely on WebView/Edge Gamepad API (Sean device report: Edge gave zero inputs).
(function () {
  var frame = document.getElementById('game');
  function btn(v) { return { pressed: v > 0.5, value: v }; }
  function poll() {
    try {
      var pads = Windows.Gaming.Input.Gamepad.gamepads;
      if (pads && pads.length > 0 && frame.contentWindow) {
        var r = pads[0].getCurrentReading();
        var b = r.buttons; // bitmask enum
        var B = Windows.Gaming.Input.GamepadButtons;
        function has(f) { return (b & f) !== 0 ? 1 : 0; }
        frame.contentWindow.__nativeShell = true;
        frame.contentWindow.__nativePadState = {
          t: Date.now(), id: 'Xbox controller',
          axes: [r.leftThumbstickX, -r.leftThumbstickY, r.rightThumbstickX, -r.rightThumbstickY],
          buttons: [
            btn(has(B.a)), btn(has(B.b)), btn(has(B.x)), btn(has(B.y)),
            btn(has(B.leftShoulder)), btn(has(B.rightShoulder)),
            btn(r.leftTrigger), btn(r.rightTrigger),
            btn(has(B.view)), btn(has(B.menu)),
            btn(has(B.leftThumbstick)), btn(has(B.rightThumbstick)),
            btn(has(B.dPadUp)), btn(has(B.dPadDown)), btn(has(B.dPadLeft)), btn(has(B.dPadRight)),
            btn(0)
          ]
        };
      }
    } catch (e) { /* keep polling */ }
  }
  setInterval(poll, 16);
  // Rumble: game posts haptics via shim below
  window.addEventListener('message', function (ev) {
    try {
      var m = typeof ev.data === 'string' ? JSON.parse(ev.data) : ev.data;
      if (!m || m.__haptic !== true) return;
      var pads = Windows.Gaming.Input.Gamepad.gamepads;
      if (!pads || pads.length === 0) return;
      var inten = Math.max(0, Math.min(1, +m.intensity || 0.5));
      var vib = new Windows.Gaming.Input.GamepadVibration();
      vib.leftMotor = inten; vib.rightMotor = inten;
      vib.leftTrigger = inten * 0.5; vib.rightTrigger = inten * 0.5;
      pads[0].vibration = vib;
      setTimeout(function () {
        try { pads[0].vibration = new Windows.Gaming.Input.GamepadVibration(); } catch (e) {}
      }, Math.max(16, +m.durationMs || 80));
    } catch (e) {}
  });
  frame.addEventListener('load', function () {
    try {
      frame.contentWindow.__nativeShell = true;
      frame.contentWindow.webkit = { messageHandlers: { haptics: { postMessage: function (m) {
        m.__haptic = true; window.postMessage(JSON.stringify(m), '*');
      } } } };
    } catch (e) {}
  });
})();
