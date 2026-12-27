return {
  bpm = 132,
  instruments = {
    lead = require("instruments.lead"),
    chip = require("instruments.chip"),
    bass_title = require("instruments.bass_title"),
    kick = require("instruments.kick"),
    hat = require("instruments.hat"),
    clap = require("instruments.clap"),
  },
  phrases = {
    tune_1 = {
      steps_per_beat = 2,
      instrument = "lead",
      steps = {
        "A4", "-", "C#5", "E5", "-", "A5", "-", "E5",
      },
    },
    tune_2 = {
      steps_per_beat = 2,
      instrument = "lead",
      steps = {
        "G5", "-", "D5", "B4", "-", "D5", "G5", "-",
      },
    },
    tune_3 = {
      steps_per_beat = 2,
      instrument = "lead",
      steps = {
        "F#5", "&", "-", "A5", "-", "F#5", "D5", "-",
      },
    },
    tune_4 = {
      steps_per_beat = 2,
      instrument = "lead",
      steps = {
        "E5", "&", "-", "-", "C#5", "D5", "E5", "-",
      },
    },
    tune_6 = {
      steps_per_beat = 2,
      instrument = "lead",
      steps = {
        "G5", "-", "A5", "B5", "-", "G5", "D5", "-",
      },
    },
    tune_7 = {
      steps_per_beat = 2,
      instrument = "lead",
      steps = {
        "E5", "-", "G5", "B5", "-", "A5", "G5", "E5",
      },
    },
    tune_8 = {
      steps_per_beat = 2,
      instrument = "lead",
      steps = {
        "A5", "&", "-", "-", "-", "E5", "A5", "-",
      },
    },
    chip_a = {
      steps_per_beat = 4,
      instrument = "chip",
      steps = {
        "A3", "C#4", "E4", "A4",
        "A3", "C#4", "E4", "A4",
        "A3", "C#4", "E4", "A4",
        "A3", "C#4", "E4", "A4",
      },
    },
    chip_g = {
      steps_per_beat = 4,
      instrument = "chip",
      steps = {
        "G3", "B3", "D4", "G4",
        "G3", "B3", "D4", "G4",
        "G3", "B3", "D4", "G4",
        "G3", "B3", "D4", "G4",
      },
    },
    chip_d = {
      steps_per_beat = 4,
      instrument = "chip",
      steps = {
        "A3", "D4", "F#4", "A4",
        "A3", "D4", "F#4", "A4",
        "A3", "D4", "F#4", "A4",
        "A3", "D4", "F#4", "A4",
      },
    },
    chip_e = {
      steps_per_beat = 4,
      instrument = "chip",
      steps = {
        "G3", "B3", "E4", "G4",
        "G3", "B3", "E4", "G4",
        "G3", "B3", "E4", "G4",
        "G3", "B3", "E4", "G4",
      },
    },
    bass = {
      steps_per_beat = 2,
      instrument = "bass_title",
      steps = {
        "A1", "A2", "A1", "A2", "A1", "A2", "A1", "A2",
      },
    },
    kick = {
      steps_per_beat = 1,
      instrument = "kick",
      steps = {
        "A2", "A2", "A2", "A2",
      },
    },
    hat = {
      steps_per_beat = 2,
      instrument = "hat",
      steps = {
        "-", "A4", "-", "A4", "-", "A4", "-", "A4",
      },
    },
    clap = {
      steps_per_beat = 1,
      instrument = "clap",
      steps = {
        "-", "A4", "-", "A4",
      },
    },
  },
  chains = {
    kick = { "kick" },
    hat = { "hat" },
    clap = { "clap" },
    tune_a = { "tune_1", "tune_2", "tune_3", "tune_4" },
    tune_b = { "tune_1", "tune_6", "tune_7", "tune_8" },
    chip_1 = { "chip_a", "chip_g", "chip_d", "chip_a" },
    chip_2 = { "chip_a", "chip_g", "chip_e", "chip_a" },
    bass_1 = { "bass", { phrase = "bass", transpose = -2 }, { phrase = "bass", transpose = 5 }, "bass" },
    bass_2 = { "bass", { phrase = "bass", transpose = -2 }, { phrase = "bass", transpose = -5 }, "bass" },
  },
  rows = {
    { false, "chip_1", "bass_1" },
    { "tune_a", "chip_1", "bass_1", "kick", "hat", loop_start = true },
    { "tune_b", "chip_2", "bass_2", "kick", "hat", "clap", loop_back = true },
  },
}
