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
        "A4", "C#5", "E5", "-",
        "A5", "-", "E5", "-",
        "G5", "-", "D5", "G5",
        "-", "B5", "-", "-",
        "A5", "-", "F#5", "A5",
        "-", "D6", "-", "-",
        "C#6", "-", "B5", "-",
        "A5", "-", "-", "-",
        "-", "-", "-", "-",
      },
    },
    low = {
      steps_per_beat = 4,
      instrument = "low",
      steps = {
        "A2", "-", "-", "-",
        "A2", "-", "A2", "-",
        "G2", "-", "-", "-",
        "G2", "-", "G2", "-",
        "D3", "-", "-", "-",
        "D3", "-", "E3", "-",
        "A2", "-", "E3", "-",
        "A2", "-", "-", "-",
        "-", "-", "-", "-",
      },
    },
    kick = {
      steps_per_beat = 4,
      instrument = "kick",
      steps = {
        "A2", "-", "-", "-",
        "A2", "-", "-", "-",
        "A2", "-", "-", "-",
        "A2", "-", "-", "-",
        "A2", "-", "-", "-",
        "A2", "-", "A2", "-",
        "A2", "-", "A2", "-",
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
