// FAR: Lone Sails — LiveSplit Auto Splitter (ASL)
// ---------------------------------------------------------------------------
// Verified to compile against LiveSplit 1.8.37's ScriptableAutoSplit
// component (CodeDom compiler).  Every block below compiles cleanly.
//
// Compilation rules learned the hard way — keep them when editing:
//   * `vars`, `timer`, `current` and `old` are `dynamic`.  Any expression that
//     mixes a dynamic value into a call makes the whole call late-bound, and
//     extension methods (Process.ReadPointer etc.) then fail to resolve
//     (CS1973).  Always copy dynamic values into a statically typed local
//     FIRST (long/int/bool), then call the extension method.
//   * `base` is a C# keyword: never use it as a field name on vars.
//   * ASL has no top-level variables; everything lives inside a block.
//
// Memory read (all read-only):
//   GameAssembly.dll + 0x10AFAB8 -> Okomotive.FarLoneSails.API (Il2CppClass*)
//   +0xB8 -> Il2CppClass.static_fields
//   +0x40 -> API._uiManagerInstance (UIManager)
//     +0x20 -> UIScreenIntro (+0x78 isRunning)
//     +0x40 -> creditsScreen (+0x44 isRunning)
//   +0x60 -> API._vehicleInstance (Vehicle)
//     +0x40 -> Vehicle.pivot (UnityEngine.Transform)
//     +0x10 -> m_CachedPtr (native Transform)
//       +0x38 -> TransformHierarchy (+0x18 TRS array, +0x20 parent indices)
//       +0x40 -> node index
//   GameAssembly.dll + 0x10AFD70 -> InputHandler (+0xB8 -> +0x21 isLocked)
//
// Splits use live Vehicle world X across all 36 checkpoint coordinates from
// sg_<x>.fb (Splits 1..36), plus End (Split 37) via ending lock/credits.
//
// TODO:
//   * Replace the hardcoded Steam path for FAROverlay.log with a dynamic
//     game-directory path (or disable debug file logging by default).
//   * Pause the timer (via isLoading / pause detection) while the game is paused.
//   * Support starting/practice from a loaded save: detect save-load start
//     and sync LiveSplit's current split index to the corresponding checkpoint.
// ---------------------------------------------------------------------------

state("FarLoneSails", "FarLoneSails.exe") {
}

startup {
    print("FAR Lone Sails splitter loaded");
    try {
        // TODO: Avoid hardcoded Steam path here too (see header TODO).
        System.IO.File.AppendAllText(
            @"C:\Program Files (x86)\Steam\steamapps\common\FAR Lone Sails\Game\FAROverlay.log",
            "[" + DateTime.Now.ToString("HH:mm:ss") + "] startup ok" + Environment.NewLine);
    } catch { }
}

init {
    // 100 Hz polling for responsive start and split detection.
    refreshRate = 100;

    // Log file next to the game; used because ASL print() output is invisible.
    // TODO: Derive from modules.First().FileName or disable debug logging.
    vars.log = @"C:\Program Files (x86)\Steam\steamapps\common\FAR Lone Sails\Game\FAROverlay.log";

    vars.gameAsmBase     = 0L;    // cached GameAssembly.dll base address
    vars.introPtr        = 0L;    // UIScreenIntro instance (0 = scene not loaded)
    vars.runSeen         = false; // this instance showed isRunning == 1
    vars.armed           = false; // cinematic started, waiting for the unlock
    vars.prevLocked      = -1;    // isLocked value at the previous poll
    vars.pendingStart    = false; // unlock observed; start{} consumes it
    vars.started         = false;
    vars.havePrevX       = false;
    vars.needStartAnchor = false;
    vars.prevX           = 0.0f;
    vars.nextSplit       = 0;
    vars.endLockTicks    = 0;

    // World X thresholds for all 36 built-in checkpoints (sg_<x>.fb).
    // Split 37 (The End) fires after checkpoint 36 when the ending locks input or credits start.
    vars.splitPos = new float[] {
        -17907.20f,   //  1 [0]  Hi Okomotive
        -16480.30f,   //  2 [1]  Uphill
        -15502.30f,   //  3 [2]  Module: Sails
        -15196.80f,   //  4 [3]  Snowfield
        -13661.60f,   //  5 [4]  Turbine
        -12642.20f,   //  6 [5]  Bridge
        -11474.00f,   //  7 [6]  Storm
        -10590.60f,   //  8 [7]  Lightning
         -9896.80f,   //  9 [8]  Module: Repair - Enter
         -9609.20f,   // 10 [9]  Module: Repair - Leave
         -8900.70f,   // 11 [10] Radio Tower - Enter
         -8223.30f,   // 12 [11] Radio Tower - Leave
         -6318.00f,   // 13 [12] Sunrise
         -5625.80f,   // 14 [13] Module: Pickup - Enter
         -5304.30f,   // 15 [14] Module: Pickup - Leave
         -4383.20f,   // 16 [15] Village
         -3370.61f,   // 17 [16] Village - Deserted
         -2811.10f,   // 18 [17] Windmill
         -1509.80f,   // 19 [18] Submarine - Enter
         -1074.50f,   // 20 [19] Submarine - Leave
           -29.30f,   // 21 [20] The Factory
           871.40f,   // 22 [21] Stern-wheeler
          1385.90f,   // 23 [22] New Wheels - Enter
          1703.50f,   // 24 [23] New Wheels - Leave
          2600.50f,   // 25 [24] Sail Boat
          5182.50f,   // 26 [25] Massive Shipwreck
          5584.70f,   // 27 [26] Rain
          6665.20f,   // 28 [27] Elevator - Bottom
          6991.80f,   // 29 [28] Elevator - Top
          7933.30f,   // 30 [29] Sunrise 2, Snowfield 2, Wind
         10309.90f,   // 31 [30] Snow Falls
         11184.00f,   // 32 [31] Train Elevator
         13239.30f,   // 33 [32] Railroad
         14394.10f,   // 34 [33] Landcruiser
         16531.50f,   // 35 [34] Volcano
         18720.00f    // 36 [35] Fracture
    };

    // Shared helper to compute Vehicle.pivot world X from Unity's TransformHierarchy.
    // Returns float.NaN if unavailable.
    vars.readVehicleX = (Func<Process, long, float>)((proc, baseAddr) => {
        try {
            IntPtr cls = proc.ReadPointer((IntPtr)(baseAddr + 0x10AFAB8));
            if (cls == IntPtr.Zero) return float.NaN;
            IntPtr sf = proc.ReadPointer(cls + 0xB8);
            if (sf == IntPtr.Zero) return float.NaN;
            IntPtr veh = proc.ReadPointer(sf + 0x60);
            if (veh == IntPtr.Zero) return float.NaN;
            IntPtr piv = proc.ReadPointer(veh + 0x40);
            if (piv == IntPtr.Zero) return float.NaN;
            IntPtr nat = proc.ReadPointer(piv + 0x10);
            if (nat == IntPtr.Zero) return float.NaN;
            IntPtr hier = proc.ReadPointer(nat + 0x38);
            if (hier == IntPtr.Zero) return float.NaN;
            int nodeIdx = -1;
            if (!proc.ReadValue<int>(nat + 0x40, out nodeIdx) || nodeIdx < 0 || nodeIdx > 100000) return float.NaN;
            IntPtr trArr  = proc.ReadPointer(hier + 0x18);
            IntPtr parArr = proc.ReadPointer(hier + 0x20);
            if (trArr == IntPtr.Zero || parArr == IntPtr.Zero) return float.NaN;

            float px = 0.0f, py = 0.0f, pz = 0.0f;
            int cur = nodeIdx;
            bool first = true;
            for (int hop = 0; hop < 32 && cur >= 0; hop++) {
                if (cur > 100000) return float.NaN;
                byte[] buf = proc.ReadBytes((IntPtr)((long)trArr + (long)cur * 0x30), 0x30);
                int par = -1;
                if (buf == null || buf.Length < 0x30 || !proc.ReadValue<int>((IntPtr)((long)parArr + (long)cur * 4), out par)) {
                    return float.NaN;
                }
                float lx = BitConverter.ToSingle(buf, 0);
                float ly = BitConverter.ToSingle(buf, 4);
                float lz = BitConverter.ToSingle(buf, 8);
                if (first) {
                    px = lx; py = ly; pz = lz;
                    first = false;
                } else {
                    float qx = BitConverter.ToSingle(buf, 16);
                    float qy = BitConverter.ToSingle(buf, 20);
                    float qz = BitConverter.ToSingle(buf, 24);
                    float qw = BitConverter.ToSingle(buf, 28);
                    float sx = BitConverter.ToSingle(buf, 32);
                    float sy = BitConverter.ToSingle(buf, 36);
                    float sz = BitConverter.ToSingle(buf, 40);
                    float vx = px * sx, vy = py * sy, vz = pz * sz;
                    float tx = 2.0f * (qy * vz - qz * vy);
                    float ty = 2.0f * (qz * vx - qx * vz);
                    float tz = 2.0f * (qx * vy - qy * vx);
                    px = lx + vx + qw * tx + (qy * tz - qz * ty);
                    py = ly + vy + qw * ty + (qz * tx - qx * tz);
                    pz = lz + vz + qw * tz + (qx * ty - qy * tx);
                }
                cur = par;
            }
            if (first || float.IsNaN(px) || float.IsInfinity(px)) return float.NaN;
            return px;
        } catch {
            return float.NaN;
        }
    });

    try {
        Process proc = game;
        if (proc != null) {
            var mod = proc.ModulesWow64Safe()
                          .FirstOrDefault(m => m.ModuleName.ToLower() == "gameassembly.dll");
            if (mod != null) {
                vars.gameAsmBase = (long)mod.BaseAddress;
                print("GameAssembly.dll resolved");
            }
        }
    } catch { }
}

start {
    if (game == null) return false;
    if ((bool)vars.started) return false;
    if (!(bool)vars.pendingStart) return false;

    vars.pendingStart    = false;
    vars.started         = true;
    vars.armed           = false;
    vars.nextSplit       = 0;
    vars.havePrevX       = false;
    vars.needStartAnchor = true;
    vars.prevX           = 0.0f;
    vars.endLockTicks    = 0;

    print("run started (new game, nextSplit=0)");
    try {
        System.IO.File.AppendAllText(
            (string)vars.log,
            "[" + DateTime.Now.ToString("HH:mm:ss") + "] START nextSplit=0" + Environment.NewLine);
    } catch { }
    return true;
}

update {
    if (game == null) return true;

    Process proc = game;
    TimerPhase phase = timer.CurrentPhase;

    try {
        long baseAddr = (long)vars.gameAsmBase;
        if (baseAddr == 0L) {
            var mod = proc.ModulesWow64Safe()
                          .FirstOrDefault(m => m.ModuleName.ToLower() == "gameassembly.dll");
            if (mod == null) return true;
            baseAddr = (long)mod.BaseAddress;
            vars.gameAsmBase = baseAddr;
        }

        // If the timer is already running or paused (e.g. manual start, or
        // script attached/reloaded mid-run), sync nextSplit once from Vehicle X.
        if (phase == TimerPhase.Running || phase == TimerPhase.Paused) {
            if ((bool)vars.started) return true;

            var readVehX = (Func<Process, long, float>)vars.readVehicleX;
            float curX = readVehX(proc, baseAddr);
            int n = 0;
            bool haveAnchor = !float.IsNaN(curX) && Math.Abs(curX) >= 0.01f;
            if (haveAnchor) {
                float[] table = (float[])vars.splitPos;
                while (n < table.Length && curX >= table[n]) n++;
                vars.prevX           = curX;
                vars.havePrevX       = true;
                vars.needStartAnchor = false;
            } else {
                vars.prevX           = 0.0f;
                vars.havePrevX       = false;
                vars.needStartAnchor = true;
            }
            vars.nextSplit    = n;
            vars.started      = true;
            vars.pendingStart = false;
            vars.armed        = false;
            vars.endLockTicks = 0;

            try {
                System.IO.File.AppendAllText(
                    (string)vars.log,
                    "[" + DateTime.Now.ToString("HH:mm:ss") + "] MIDRUN SYNC vehX=" + curX.ToString("F2") + " nextSplit=" + n + Environment.NewLine);
            } catch { }
            return true;
        }

        if (phase != TimerPhase.NotRunning) return true;

        // ---- the two start-of-run signals -------------------------------
        //   UIScreenIntro.isRunning (+0x78)  1 = "press any key" screen up
        //   InputHandler.isLocked  (+0x21)   1 = input blocked
        IntPtr apiCls = proc.ReadPointer((IntPtr)(baseAddr + 0x10AFAB8));
        if (apiCls == IntPtr.Zero) return true;
        IntPtr apiF = proc.ReadPointer(apiCls + 0xB8);
        if (apiF == IntPtr.Zero) return true;
        IntPtr uiMgr = proc.ReadPointer(apiF + 0x40);
        IntPtr intro = uiMgr != IntPtr.Zero ? proc.ReadPointer(uiMgr + 0x20) : IntPtr.Zero;

        IntPtr inpCls = proc.ReadPointer((IntPtr)(baseAddr + 0x10AFD70));
        if (inpCls == IntPtr.Zero) return true;
        IntPtr inpF = proc.ReadPointer(inpCls + 0xB8);
        if (inpF == IntPtr.Zero) return true;

        byte locked = 0;
        if (!proc.ReadValue<byte>(inpF + 0x21, out locked)) return true;
        if (locked > 1) return true;

        int running = -1;
        if (intro != IntPtr.Zero) {
            byte r = 0;
            if (proc.ReadValue<byte>(intro + 0x78, out r) && r <= 1) running = r;
        }

        long introPtr  = (long)intro;
        long lastIntro = (long)vars.introPtr;
        bool runSeen   = (bool)vars.runSeen;
        bool armed     = (bool)vars.armed;

        // Intro instance identity separates a scene load (object vanishes) from
        // the player pressing a key (same object, isRunning flips 1 -> 0).
        if (introPtr == 0L) {
            if (lastIntro != 0L) { armed = false; runSeen = false; }
        } else if (introPtr != lastIntro) {
            armed = false;
            runSeen = (running == 1);
        } else if (running == 1) {
            runSeen = true;
        } else if (running == 0 && runSeen && !armed) {
            armed = true;
            print("cinematic started");
            try { System.IO.File.AppendAllText((string)vars.log, "[" + DateTime.Now.ToString("HH:mm:ss") + "] cinematic started" + Environment.NewLine); } catch { }
        }
        vars.introPtr = introPtr;
        vars.runSeen  = runSeen;

        int prevLocked = (int)vars.prevLocked;

        // Path A - a new run started while being watched:
        //          cinematic (isRunning 1->0) then unlock (isLocked 1->0).
        //          Do NOT set vars.started here; start{} must see started==false
        //          so it can return true and start LiveSplit's timer.
        if (armed && prevLocked == 1 && locked == 0) {
            armed = false;
            vars.pendingStart = true;
            print("cinematic finished");
            try { System.IO.File.AppendAllText((string)vars.log, "[" + DateTime.Now.ToString("HH:mm:ss") + "] cinematic finished (pendingStart)" + Environment.NewLine); } catch { }
        }

        vars.prevLocked = (int)locked;
        vars.armed = armed;
    } catch { }
    return true;
}

split {
    if (game == null) return false;
    if (!(bool)vars.started) return false;
    Process proc = game;
    try {
        long baseAddr = (long)vars.gameAsmBase;
        if (baseAddr == 0L) return false;

        float[] table = (float[])vars.splitPos;
        int n = (int)vars.nextSplit;
        if (n > table.Length) return false;

        // Split 37 (The End): after all 36 checkpoints have fired, trigger on ending
        // cutscene input-lock (isLocked==1 && menuOn==0 for 3 ticks) or creditsScreen.
        if (n == table.Length) {
            IntPtr cls = proc.ReadPointer((IntPtr)(baseAddr + 0x10AFAB8));
            IntPtr sf  = (cls != IntPtr.Zero) ? proc.ReadPointer(cls + 0xB8) : IntPtr.Zero;
            IntPtr uiMgr = (sf != IntPtr.Zero) ? proc.ReadPointer(sf + 0x40) : IntPtr.Zero;
            IntPtr credits = (uiMgr != IntPtr.Zero) ? proc.ReadPointer(uiMgr + 0x40) : IntPtr.Zero;
            byte crRun = 0;
            if (credits != IntPtr.Zero && proc.ReadValue<byte>(credits + 0x44, out crRun) && crRun == 1) {
                vars.nextSplit = table.Length + 1;
                try { System.IO.File.AppendAllText((string)vars.log, "[" + DateTime.Now.ToString("HH:mm:ss") + "] SPLIT 37 End (credits)" + Environment.NewLine); } catch { }
                return true;
            }

            IntPtr inpCls = proc.ReadPointer((IntPtr)(baseAddr + 0x10AFD70));
            IntPtr inpF   = (inpCls != IntPtr.Zero) ? proc.ReadPointer(inpCls + 0xB8) : IntPtr.Zero;
            byte locked = 0, menuOn = 0;
            if (inpF != IntPtr.Zero &&
                proc.ReadValue<byte>(inpF + 0x21, out locked) &&
                proc.ReadValue<byte>(inpF + 0x22, out menuOn)) {
                int ticks = (int)vars.endLockTicks;
                ticks = (locked == 1 && menuOn == 0) ? (ticks + 1) : 0;
                vars.endLockTicks = ticks;
                if (ticks >= 3) {
                    vars.nextSplit = table.Length + 1;
                    try { System.IO.File.AppendAllText((string)vars.log, "[" + DateTime.Now.ToString("HH:mm:ss") + "] SPLIT 37 End (cutscene)" + Environment.NewLine); } catch { }
                    return true;
                }
            }
            return false;
        }

        var readVehX = (Func<Process, long, float>)vars.readVehicleX;
        float curX = readVehX(proc, baseAddr);

        if (float.IsNaN(curX)) return false;

        // Wait until Vehicle leaves Base origin (0,0,0) in a new game before tracking crossings.
        if ((bool)vars.needStartAnchor) {
            if (Math.Abs(curX) < 0.01f) return false;
            vars.needStartAnchor = false;
            vars.prevX           = curX;
            vars.havePrevX       = true;
            try { System.IO.File.AppendAllText((string)vars.log, "[" + DateTime.Now.ToString("HH:mm:ss") + "] ANCHOR vehX=" + curX.ToString("F2") + Environment.NewLine); } catch { }
            return false;
        }

        if (!(bool)vars.havePrevX) {
            vars.prevX     = curX;
            vars.havePrevX = true;
            return false;
        }

        float prevX = (float)vars.prevX;
        vars.prevX = curX;

        // Teleport / scene-unload guard: ignore sudden jumps > 500 units per poll.
        if (Math.Abs(curX - prevX) > 500.0f) return false;

        float threshold = table[n];
        if (prevX < threshold && curX >= threshold) {
            int fired = n + 1;
            n++;
            vars.nextSplit = n;
            print("split " + fired + " at vehX=" + curX);
            try { System.IO.File.AppendAllText((string)vars.log, "[" + DateTime.Now.ToString("HH:mm:ss") + "] SPLIT " + fired + " vehX=" + curX.ToString("F2") + " nextSplit=" + n + Environment.NewLine); } catch { }
            return true;
        }
    } catch { }
    return false;
}

onReset {
    vars.nextSplit       = 0;
    vars.started         = false;
    vars.armed           = false;
    vars.runSeen         = false;
    vars.prevLocked      = -1;
    vars.pendingStart    = false;
    vars.havePrevX       = false;
    vars.needStartAnchor = false;
    vars.prevX           = 0.0f;
    vars.endLockTicks    = 0;
    try {
        System.IO.File.AppendAllText(
            (string)vars.log,
            "[" + DateTime.Now.ToString("HH:mm:ss") + "] onReset" + Environment.NewLine);
    } catch { }
}

exit {
    vars.gameAsmBase = 0L;
}