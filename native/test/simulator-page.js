// Added to the page only for the simulator test (native/test/simulator.sh). Starts a short workout by itself.
setTimeout(() => {
  const seg = (phase, dur, label) => ({ phase, dur, label });
  LEVELS[0].sessions[0].segs = [seg('walk', 35, 'Warm-up Walk'), seg('run', 25, 'Run'), seg('walk', 20, 'Walk'), seg('run', 20, 'Run'), seg('walk', 15, 'Cool-down Walk')];
  selLvl = 0; selSess = 0; startWorkout(null); doStartPause();
}, 3000);
// After the finish screen has been seen for a while, go back home
setInterval(() => { if ($('sDone').classList.contains('active') && document.visibilityState === 'visible') { window.seen = (window.seen || 0) + 1; if (window.seen === 14) goHome(); } }, 1000);
