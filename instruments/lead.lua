return {
  volume = 0.24,
  reverb = 0.12,
  delay_send = 0.15,
  parts = {
    {
      model = synth.VA,
      timbre = 0.4,
      morph = 1,
      hold = 40,
      decay = 260,
    },
    {
      model = synth.VA,
      timbre = 0.3,
      morph = 1,
      amp = 0.5,
      hold = 40,
      decay = 200,
      detune = 9,
    },
  },
}
