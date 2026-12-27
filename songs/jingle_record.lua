return {
  bpm = 132,
  instruments = {
    lead = require("instruments.lead"),
    low = require("instruments.low"),
  },
  phrases = {
    tune = {
      steps_per_beat = 4,
      instrument = "lead",
      steps = {
        "A5", "C#6", "E6", "A5",
        "C#6", "E6", "A6", "-",
        "-", "-", "-", "-",
      },
    },
    low = {
      steps_per_beat = 4,
      instrument = "low",
      steps = {
        "-", "-", "-", "-",
        "-", "-", "A3", "-",
        "-", "-", "-", "-",
      },
    },
  },
  chains = {
    tune = { "tune" },
    low = { "low" },
  },
  rows = {
    { "tune", "low", stop = true },
  },
}
