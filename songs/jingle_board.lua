return {
  bpm = 132,
  instruments = {
    lead = require("instruments.lead"),
    low = require("instruments.low"),
    kick = require("instruments.kick"),
  },
  phrases = {
    tune = {
      steps_per_beat = 4,
      instrument = "lead",
      steps = {
        "E5", "-", "E5", "E5",
        "-", "F#5", "-", "G5",
        "-", "F#5", "G5", "-",
        "A5", "-", "-", "-",
        "-", "-", "-", "-",
      },
    },
    low = {
      steps_per_beat = 4,
      instrument = "low",
      steps = {
        "A2", "-", "-", "-",
        "D3", "-", "-", "G2",
        "-", "-", "-", "-",
        "A2", "-", "-", "-",
        "-", "-", "-", "-",
      },
    },
    kick = {
      steps_per_beat = 4,
      instrument = "kick",
      steps = {
        "A2", "-", "-", "-",
        "A2", "-", "-", "A2",
        "-", "-", "-", "-",
        "A2", "-", "-", "-",
        "-", "-", "-", "-",
      },
    },
  },
  chains = {
    tune = { "tune" },
    low = { "low" },
    kick = { "kick" },
  },
  rows = {
    { "tune", "low", "kick", stop = true },
  },
}
