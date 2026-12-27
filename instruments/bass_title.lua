return {
  volume = 0.208,
  parts = {
    {
      model = synth.VA_VCF,
      harmonics = 0.55,
      timbre = 0.42,
      morph = 0.1,
      filter = synth.HIGHPASS,
      cutoff = 0.12,
      decay = 130,
    },
    {
      model = synth.VA_VCF,
      harmonics = 0.55,
      timbre = 0.42,
      morph = 0.4,
      amp = 0.8,
      decay = 104,
      transpose = 12,
      detune = 5,
    },
  },
}
