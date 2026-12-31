"""Seamless cloud-like noise, four different layers in one picture: python art/nature/noise.py"""
import numpy as np

from common import OUT, save

rng = np.random.default_rng(1)
f = np.fft.fftfreq(512) * 512
k = np.hypot(*np.meshgrid(f, f))
layers = []
for power, low in ((1.7, 2), (1.5, 4), (1.2, 8), (0.8, 24)):
    amp = np.where(k >= low, 1 / np.maximum(k, 1) ** power, 0)
    a = np.fft.ifft2(np.fft.fft2(rng.normal(size=(512, 512))) * amp).real
    layers.append(np.clip(a / a.std() * 0.18 + 0.5, 0, 1))
save(f"{OUT}/noise.png", np.dstack(layers))
