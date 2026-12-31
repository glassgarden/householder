# usage: check_renders.py <dir>: asserts on the NRT renders made by run_tests.sh (see render.scd)
import sys, numpy as np, soundfile as sf
D = sys.argv[1]
fails = 0

def load(n):
    x, sr = sf.read(f'{D}/{n}.wav')
    assert not np.isnan(x).any(), n + ': NaN'
    return x, sr

def tail(n):
    """seconds after the burst until the wet sum falls 40 dB under its peak (4 s max)"""
    x, sr = load(n)
    m = x[:4 * sr].mean(1)
    # a 250 ms window sliding by 50 ms: long enough to bridge the gaps between discrete echoes
    w, hop = int(0.25 * sr), int(0.05 * sr)
    env = np.array([np.sqrt((m[i:i + w] ** 2).mean()) for i in range(0, len(m) - w, hop)])
    db = 20 * np.log10(env + 1e-9)
    pk = db.argmax()
    below = np.where(db[pk:] < db[pk] - 40)[0]
    return below[0] * 0.05 if len(below) else 4.0

def rms(n, t0, t1):
    x, sr = load(n)
    return np.sqrt((x[int(t0 * sr):int(t1 * sr)] ** 2).mean(0))

def corr(n, t0, t1):
    x, sr = load(n)
    s = x[int(t0 * sr):int(t1 * sr)]
    return np.corrcoef(s[:, 0], s[:, 1])[0, 1]

def check(what, ok):
    global fails
    print(('OK   ' if ok else 'FAIL ') + what)
    fails += 0 if ok else 1

t = {n: tail(n) for n in ('d0', 'd50', 'd70', 'big')}
check(f"decay 0 is one reflection: tail {t['d0']:.2f} s <= 0.4", t['d0'] <= 0.4)
check(f"decay grows: 0.5 -> {t['d50']:.2f} s < 0.7 -> {t['d70']:.2f} s", t['d50'] < t['d70'])
check(f"a bigger room rings longer: {t['big']:.2f} s > {t['d50']:.2f} s", t['big'] > t['d50'])
sing = rms('d100', 7.5, 10)
x, _ = load('d100')
check(f"decay 1 sings on its own (rms {sing.round(3)}) and stays under full scale (peak {np.abs(x).max():.2f})",
      sing.min() > 0.05 and np.abs(x).max() < 1.0)
check(f"tone extremes don't sing at decay 0.6: tails {tail('t0'):.2f} / {tail('t1'):.2f} s",
      tail('t0') < 4 and tail('t1') < 4)
def centroid(n, t0, t1):
    x, sr = load(n)
    m = x[int(t0 * sr):int(t1 * sr)].mean(1)
    w = np.abs(np.fft.rfft(m * np.hanning(len(m)))) ** 2
    return (w * np.fft.rfftfreq(len(m), 1 / sr)).sum() / w.sum()

# a tiny, unmodulated room sings a note, not a screech (it used to land near 7 / SIZE: 4.6 kHz)
for n in ('tiny', 'tiny4'):
    c, r = centroid(n, 7.5, 10), rms(n, 7.5, 10).min()
    check(f"{n} room at decay 1 sings a note: rms {r:.2f}, centroid {c:.0f} Hz < 1600", r > 0.05 and c < 1600)
# the pedal sings at 3:30 (0.85) in a small room with spread lines; ours must too, in stereo, as a note.
# before 4 s nothing plays after the burst, so what's left is the room itself
for n in ('sing85', 'sing85b'):
    c, r = centroid(n, 3, 3.9), rms(n, 3, 3.9).min()
    check(f"{n}: a small stereo room sings at decay 0.85: rms {r:.3f}, centroid {c:.0f} Hz < 1600", r > 0.05 and c < 1600)
n20, n100 = [20 * np.log10(rms(n, 3, 3.9).mean() + 1e-9) for n in ('n20', 'n100')]
check(f"NOISE at the top is loud hiss: {n100:.0f} dB vs {n20:.0f} dB at the default", 45 < n100 - n20 < 65 and n100 < -35)
c = corr('d50', 4.2, 7)
check(f"stereo: a left-only tone blooms into the right (R/L rms {rms('d50', 4.2, 7).round(3)})",
      rms('d50', 4.2, 7)[1] > 0.1 * rms('d50', 4.2, 7)[0])
check(f"mono field: identical sides (corr {corr('mono', 4.2, 7):.3f})", corr('mono', 4.2, 7) > 0.999)
check(f"mono > stereo: wide (corr {corr('mw', 4.2, 7):.3f} < 0.8), centred (rms {rms('mw', 4.2, 7).round(3)})",
      corr('mw', 4.2, 7) < 0.8 and abs(np.log(rms('mw', 4.2, 7)[0] / rms('mw', 4.2, 7)[1])) < 0.5)
by = rms('byp', 7.5, 10)
check(f"bypass with trails off: the dry left only (rms {by.round(3)})", by[1] < 1e-4 and by[0] > 0.02)
dry = rms('dry', 7.5, 10)
check(f"bypass level equals mix 0 (dry): {by[0]:.4f} vs {dry[0]:.4f}", abs(by[0] - dry[0]) < 0.002)
print('RENDER CHECKS ' + ('PASSED' if fails == 0 else f'FAILED: {fails}'))
sys.exit(1 if fails else 0)
