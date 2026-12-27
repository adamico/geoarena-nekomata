return {
  bpm = 92,
  instruments = {
    roar_closed = require("instruments.roar_closed"),
    roar_open = require("instruments.roar_open"),
    boom = require("instruments.boom"),
    thud = require("instruments.thud"),
    clap_heavy = require("instruments.clap_heavy"),
    hat = require("instruments.hat"),
    horn_closed = require("instruments.horn_closed"),
    horn_open = require("instruments.horn_open"),
  },
  phrases = {
    shut_1 = {
      steps_per_beat = 4,
      instrument = "roar_closed",
      steps = {
        { note = "A1", cmd = "CUT70" }, { note = "-", cmd = "CUT71" }, { note = "A1", cmd = "CUT72" }, { note = "A1", cmd = "CUT73" },
        { note = "-", cmd = "CUT74" }, { note = "A1", cmd = "CUT75" }, { note = "A1", cmd = "CUT76" }, { note = "-", cmd = "CUT77" },
        { note = "A1", cmd = "CUT78" }, { note = "-", cmd = "CUT79" }, { note = "A1", cmd = "CUT7A" }, { note = "G1", cmd = "CUT7B" },
        { note = "-", cmd = "CUT7C" }, { note = "G1", cmd = "CUT7D" }, { note = "E1", cmd = "CUT7E" }, { note = "-", cmd = "CUT80" },
      },
    },
    shut_2 = {
      steps_per_beat = 4,
      instrument = "roar_closed",
      steps = {
        { note = "A1", cmd = "CUT80" }, { note = "-", cmd = "CUT81" }, { note = "A1", cmd = "CUT82" }, { note = "A1", cmd = "CUT83" },
        { note = "-", cmd = "CUT84" }, { note = "A1", cmd = "CUT85" }, { note = "A1", cmd = "CUT86" }, { note = "-", cmd = "CUT87" },
        { note = "A1", cmd = "CUT88" }, { note = "-", cmd = "CUT89" }, { note = "D2", cmd = "CUT8A" }, { note = "D2", cmd = "CUT8B" },
        { note = "-", cmd = "CUT8C" }, { note = "G1", cmd = "CUT8D" }, { note = "G1", cmd = "CUT8E" }, { note = "-", cmd = "CUT8F" },
      },
    },
    shut_3 = {
      steps_per_beat = 4,
      instrument = "roar_closed",
      steps = {
        { note = "A1", cmd = "CUT8F" }, { note = "-", cmd = "CUT8E" }, { note = "A1", cmd = "CUT8D" }, { note = "A1", cmd = "CUT8C" },
        { note = "-", cmd = "CUT8B" }, { note = "A1", cmd = "CUT8A" }, { note = "A1", cmd = "CUT89" }, { note = "-", cmd = "CUT88" },
        { note = "A1", cmd = "CUT87" }, { note = "-", cmd = "CUT86" }, { note = "A1", cmd = "CUT85" }, { note = "G1", cmd = "CUT84" },
        { note = "-", cmd = "CUT83" }, { note = "G1", cmd = "CUT82" }, { note = "E1", cmd = "CUT81" }, { note = "-", cmd = "CUT80" },
      },
    },
    shut_4 = {
      steps_per_beat = 4,
      instrument = "roar_closed",
      steps = {
        { note = "A1", cmd = "CUT80" }, { note = "-", cmd = "CUT7E" }, { note = "A1", cmd = "CUT7D" }, { note = "A1", cmd = "CUT7C" },
        { note = "-", cmd = "CUT7B" }, { note = "A1", cmd = "CUT7A" }, { note = "A1", cmd = "CUT79" }, { note = "-", cmd = "CUT78" },
        { note = "A1", cmd = "CUT77" }, { note = "-", cmd = "CUT76" }, { note = "D2", cmd = "CUT75" }, { note = "D2", cmd = "CUT74" },
        { note = "-", cmd = "CUT73" }, { note = "G1", cmd = "CUT72" }, { note = "G1", cmd = "CUT71" }, { note = "-", cmd = "CUT70" },
      },
    },
    sweep = {
      steps_per_beat = 4,
      instrument = "roar_open",
      steps = {
        { note = "A1", cmd = "CUT80" }, { note = "-", cmd = "CUT86" }, { note = "A1", cmd = "CUT8C" }, { note = "A1", cmd = "CUT93" },
        { note = "-", cmd = "CUT99" }, { note = "A1", cmd = "CUTA0" }, { note = "A1", cmd = "CUTA6" }, { note = "-", cmd = "CUTAD" },
        { note = "A1", cmd = "CUTB3" }, { note = "-", cmd = "CUTBA" }, { note = "A1", cmd = "CUTC0" }, { note = "G1", cmd = "CUTC7" },
        { note = "-", cmd = "CUTCD" }, { note = "G1", cmd = "CUTD3" }, { note = "E1", cmd = "CUTDA" }, { note = "-", cmd = "CUTE0" },
      },
    },
    open_1 = {
      steps_per_beat = 4,
      instrument = "roar_open",
      steps = {
        { note = "A1", cmd = "CUTE0" }, { note = "-", cmd = "CUTE0" }, { note = "A1", cmd = "CUTE0" }, { note = "A1", cmd = "CUTE0" },
        { note = "-", cmd = "CUTE0" }, { note = "A1", cmd = "CUTE0" }, { note = "A1", cmd = "CUTE0" }, { note = "-", cmd = "CUTE0" },
        { note = "A1", cmd = "CUTE0" }, { note = "-", cmd = "CUTE0" }, { note = "A1", cmd = "CUTE0" }, { note = "G1", cmd = "CUTE0" },
        { note = "-", cmd = "CUTE0" }, { note = "G1", cmd = "CUTE0" }, { note = "E1", cmd = "CUTE0" }, { note = "-", cmd = "CUTE0" },
      },
    },
    open_2 = {
      steps_per_beat = 4,
      instrument = "roar_open",
      steps = {
        { note = "A1", cmd = "CUTE0" }, { note = "-", cmd = "CUTE0" }, { note = "A1", cmd = "CUTE0" }, { note = "A1", cmd = "CUTE0" },
        { note = "-", cmd = "CUTE0" }, { note = "A1", cmd = "CUTE0" }, { note = "A1", cmd = "CUTE0" }, { note = "-", cmd = "CUTE0" },
        { note = "A1", cmd = "CUTE0" }, { note = "-", cmd = "CUTE0" }, { note = "D2", cmd = "CUTE0" }, { note = "D2", cmd = "CUTE0" },
        { note = "-", cmd = "CUTE0" }, { note = "G1", cmd = "CUTE0" }, { note = "G1", cmd = "CUTE0" }, { note = "-", cmd = "CUTE0" },
      },
    },
    boom = {
      steps_per_beat = 2,
      instrument = "boom",
      steps = {
        "A2", "-", "A2", "-", "A2", "-", "A2", "A2",
      },
    },
    thud = {
      steps_per_beat = 1,
      instrument = "thud",
      steps = {
        "-", "A4", "-", "A4",
      },
    },
    clap = {
      steps_per_beat = 1,
      instrument = "clap_heavy",
      steps = {
        "-", "A4", "-", "A4",
      },
    },
    hat = {
      steps_per_beat = 2,
      instrument = "hat",
      steps = {
        "-", "A4", "-", "A4", "-", "A4", "-", "A4",
      },
    },
    horn_c1 = {
      steps_per_beat = 1,
      instrument = "horn_closed",
      steps = {
        "A2", "-", "-", "G2",
      },
    },
    horn_c2 = {
      steps_per_beat = 1,
      instrument = "horn_closed",
      steps = {
        "A2", "-", "-", "-",
      },
    },
    horn_c3 = {
      steps_per_beat = 1,
      instrument = "horn_closed",
      steps = {
        "A2", "-", "-", "D3",
      },
    },
    horn_c4 = {
      steps_per_beat = 1,
      instrument = "horn_closed",
      steps = {
        "E3", "-", "D3", "-",
      },
    },
    horn_1 = {
      steps_per_beat = 1,
      instrument = "horn_open",
      steps = {
        "A2", "-", "-", "G2",
      },
    },
    horn_2 = {
      steps_per_beat = 1,
      instrument = "horn_open",
      steps = {
        "A2", "-", "-", "-",
      },
    },
    horn_3 = {
      steps_per_beat = 1,
      instrument = "horn_open",
      steps = {
        "A2", "-", "-", "D3",
      },
    },
    horn_4 = {
      steps_per_beat = 1,
      instrument = "horn_open",
      steps = {
        "E3", "-", "D3", "-",
      },
    },
  },
  chains = {
    shut_1 = { "shut_1" },
    shut_2 = { "shut_2" },
    shut_3 = { "shut_3" },
    shut_4 = { "shut_4" },
    sweep = { "sweep" },
    open_1 = { "open_1" },
    open_2 = { "open_2" },
    boom = { "boom" },
    thud = { "thud" },
    clap = { "clap" },
    hat = { "hat" },
    horn_c1 = { "horn_c1" },
    horn_c2 = { "horn_c2" },
    horn_c3 = { "horn_c3" },
    horn_c4 = { "horn_c4" },
    horn_1 = { "horn_1" },
    horn_2 = { "horn_2" },
    horn_3 = { "horn_3" },
    horn_4 = { "horn_4" },
  },
  rows = {
    { "shut_1", "boom", "thud", false, "horn_c1", loop_start = true },
    { "shut_2", "boom", "thud", false, "horn_c2" },
    { "shut_3", "boom", "thud", false, "horn_c3" },
    { "shut_4", "boom", "thud", false, "horn_c4", loop_back = true },
    { "sweep", "boom", "clap", "hat", "horn_1" },
    { "open_2", "boom", "clap", "hat", "horn_2", loop_start = true },
    { "open_1", "boom", "clap", "hat", "horn_3" },
    { "open_2", "boom", "clap", "hat", "horn_4" },
    { "open_1", "boom", "clap", "hat", "horn_1", loop_back = true },
  },
}
