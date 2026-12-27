return {
  bpm = 84,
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
        "A4", "-", "G4", "-",
        "E4", "-", "D4", "-",
        "A3", "-", "-", "-",
        "-", "-",
      },
    },
    low = {
      steps_per_beat = 4,
      instrument = "low",
      steps = {
        "A2", "-", "-", "-",
        "G2", "-", "-", "-",
        "A1", "-", "-", "-",
        "-", "-",
      },
    },
    kick = {
      steps_per_beat = 4,
      instrument = "kick",
      steps = {
        "A2", "-", "-", "-",
        "-", "-", "-", "-",
        "A2", "-", "-", "-",
        "-", "-",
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
