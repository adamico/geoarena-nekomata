return {
  volume = 0.2,
  reverb = 0.35,
  parts = {
    {
      model = synth.WAVESHAPING,
      harmonics = 0.5,
      timbre = 0.42,
      morph = 0.4,
      shape = synth.ADSR,
      attack = 60,
      release = 250,
    },
    {
      model = synth.VA_VCF,
      harmonics = 0.6,
      timbre = 0.3,
      morph = 0.1,
      amp = 0.5,
      shape = synth.ADSR,
      attack = 60,
      release = 250,
      transpose = 12,
      detune = 8,
    },
  },
}
