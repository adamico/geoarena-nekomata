return {
  volume = 0.368,
  parts = {
    {
      model = synth.WAVESHAPING,
      harmonics = 0.4,
      timbre = 0.6,
      morph = 0.5,
      filter = synth.LOWPASS,
      cutoff = 0.88,
      resonance = 0.35,
      decay = 210,
    },
    {
      model = synth.VA_VCF,
      harmonics = 0.7,
      timbre = 0.55,
      morph = 0.1,
      filter = synth.LOWPASS,
      cutoff = 0.88,
      resonance = 0.35,
      amp = 0.8,
      decay = 190,
      transpose = 12,
      detune = 7,
    },
  },
}
