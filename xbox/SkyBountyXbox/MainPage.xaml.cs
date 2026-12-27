using System;
using System.Globalization;
using Windows.Gaming.Input;
using Windows.UI.Xaml;
using Windows.UI.Xaml.Controls;
using Windows.UI.Xaml.Navigation;

namespace SkyBountyXbox
{
    public sealed partial class MainPage : Page
    {
        private DispatcherTimer _timer;
        private bool _loaded;
        public MainPage()
        {
            InitializeComponent();
            GameView.NavigationCompleted += async (s, e) =>
            {
                _loaded = true;
                // Shim: native shell flag + haptics bridge via ScriptNotify
                try {
                    await GameView.InvokeScriptAsync("eval", new[] {
                      "window.__nativeShell=true;window.webkit=window.webkit||{messageHandlers:{haptics:{postMessage:function(m){window.external.notify(JSON.stringify(m));}}}};"
                    });
                } catch { }
            };
            GameView.ScriptNotify += OnScriptNotify;
            GameView.Navigate(new Uri("ms-appx-web:///game.html"));
            _timer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(16) };
            _timer.Tick += OnTick;
            _timer.Start();
        }
        private void OnScriptNotify(object sender, NotifyEventArgs e)
        {
            // Rumble: parse intensity/duration crudely, drive first gamepad
            try {
                var pads = Gamepad.Gamepads;
                if (pads.Count == 0) return;
                double intensity = 0.5; int duration = 80;
                var s = e.Value ?? "";
                // minimal extraction
                intensity = Extract(s, "intensity", 0.5);
                duration = (int)Extract(s, "durationMs", 80);
                var vib = new GamepadVibration { LeftMotor = intensity, RightMotor = intensity, LeftTrigger = intensity * 0.5, RightTrigger = intensity * 0.5 };
                pads[0].Vibration = vib;
                var t = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(Math.Max(16, duration)) };
                t.Tick += (a, b) => { t.Stop(); try { pads[0].Vibration = new GamepadVibration(); } catch { } };
                t.Start();
            } catch { }
        }
        private static double Extract(string s, string key, double def)
        {
            int i = s.IndexOf(key, StringComparison.OrdinalIgnoreCase);
            if (i < 0) return def;
            i = s.IndexOf(':', i); if (i < 0) return def; i++;
            int j = i; while (j < s.Length && (char.IsDigit(s[j]) || s[j]=='.' || s[j]=='-' || s[j]==' ')) j++;
            double v; return double.TryParse(s.Substring(i, j-i).Trim(), NumberStyles.Any, CultureInfo.InvariantCulture, out v) ? v : def;
        }
        private static string N(double v) => v.ToString("0.000", CultureInfo.InvariantCulture);
        private async void OnTick(object sender, object e)
        {
            if (!_loaded) return;
            try {
                var pads = Gamepad.Gamepads;
                if (pads.Count == 0) return;
                var r = pads[0].GetCurrentReading();
                var b = r.Buttons;
                Func<GamepadButtons, string> B = f => { int v=(b & f)!=0?1:0; return "{pressed:"+(v==1?"true":"false")+",value:"+v+"}"; };
                Func<double,string> T = v => "{pressed:"+(v>0.5?"true":"false")+",value:"+N(v)+"}";
                // Standard mapping order matching iOS shell / JS: A B X Y LB RB LT RT View Menu L3 R3 DUp DDown DLeft DRight Home
                string js = "window.__nativePadState={buttons:[" +
                  B(GamepadButtons.A)+","+B(GamepadButtons.B)+","+B(GamepadButtons.X)+","+B(GamepadButtons.Y)+","+
                  B(GamepadButtons.LeftShoulder)+","+B(GamepadButtons.RightShoulder)+","+
                  T(r.LeftTrigger)+","+T(r.RightTrigger)+","+
                  B(GamepadButtons.View)+","+B(GamepadButtons.Menu)+","+
                  B(GamepadButtons.LeftThumbstick)+","+B(GamepadButtons.RightThumbstick)+","+
                  B(GamepadButtons.DPadUp)+","+B(GamepadButtons.DPadDown)+","+B(GamepadButtons.DPadLeft)+","+B(GamepadButtons.DPadRight)+","+"{pressed:false,value:0}]," +
                  "axes:["+N(r.LeftThumbstickX)+","+N(-r.LeftThumbstickY)+","+N(r.RightThumbstickX)+","+N(-r.RightThumbstickY)+"]," +
                  "t:Date.now(),id:'Xbox controller'};";
                await GameView.InvokeScriptAsync("eval", new[] { js });
            } catch { }
        }
    }
}
