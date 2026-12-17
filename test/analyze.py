# usage: analyze.py file.wav  -> NaN/peak, wet RMS envelope (dB, 250 ms windows) of the first 4 s
# (the burst's tail), the decay time to -40 dB, and L/R correlation
import sys, numpy as np, soundfile as sf
x, sr = sf.read(sys.argv[1])
peak = np.abs(x).max()
print('nan', bool(np.isnan(x).any()), 'peak', round(float(peak), 3))
m = x.mean(1)
w = int(0.25 * sr)
env = [20 * np.log10(np.sqrt((m[i:i + w] ** 2).mean()) + 1e-9) for i in range(0, 4 * sr - w + 1, w)]
print('tail dB', ' '.join(f'{v:.0f}' for v in env))
ref = max(env); t40 = next((i * 0.25 for i, v in enumerate(env) if i > env.index(ref) and v < ref - 40), None)
print('t(-40dB)', t40 if t40 is not None else '>4s')
s = x[int(4.2 * sr):int(7 * sr)]
print('tone rms L/R', np.sqrt((s ** 2).mean(0)).round(3), 'LRcorr', np.corrcoef(s[:, 0], s[:, 1])[0, 1].round(3))
s = x[int(7.5 * sr):int(10 * sr)]
print('7.5-10 s rms L/R', np.sqrt((s ** 2).mean(0)).round(3))
