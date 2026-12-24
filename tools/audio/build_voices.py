"""Makes every spoken line of the game from the table below.

The voices come from the free model Kokoro-82M (Apache 2.0, hexgrad). It is not
in this repository. To make the files again, put these into one folder:
  https://huggingface.co/hexgrad/Kokoro-82M at f3ff3571791e39611d31c381e3a41a3af07b4987:
    kokoro-v1_0.pth  config.json  voices/<voice>.pt
  the same repository at e6a2633a6081, into src/:
    models.py  istftnet.py  plbert.py
Needs Python with torch, transformers and scipy, and ffmpeg with libvorbis.
`check` also needs whisperx with the model large-v3.

  python -I build_voices.py make  --model DIR --out DIR [--ffmpeg PATH] [--only PART]
  python -I build_voices.py check --out DIR [--whisper DIR] [--only PART]
  python    build_voices.py install --out DIR        (in the repository, no torch)

`install` copies the sounds to assets/audio/voices, writes manifest.json there
and the bank scripts/audio/voice_palette.gd.
"""
import argparse
import hashlib
import json
import math
import pathlib
import re
import shutil
import subprocess
import sys
import types

RATE = 24000
FRAME = 600  # samples of one step of the predicted pitch pair (2 x 300)
SOURCE = "https://huggingface.co/hexgrad/Kokoro-82M"
REVISION = "f3ff3571791e39611d31c381e3a41a3af07b4987"
WEIGHTS_SHA256 = "496dba118d1a58f5f3db2efc88dbdc216e0483fc89fe6e47ee1f2c53f18ad1e4"

# Who speaks: voice, speed, pitch (1.0 as the model says it), liveliness (how
# far the pitch moves around its middle) and the row of the voice file. The
# model picks a row by the length of the text; the rows for very short texts are
# thin, so short lines borrow the row of a longer sentence.
CAST = {
    "warriors": {"voice": "bm_george", "speed": 1.08, "pitch": 0.94, "lively": 1.1, "row": 40},
    "archers": {"voice": "bf_isabella", "speed": 1.0, "pitch": 1.0, "lively": 1.0, "row": 40},
    "riders": {"voice": "bm_fable", "speed": 1.08, "pitch": 1.06, "lively": 1.25, "row": 40},
    "siege": {"voice": "bm_lewis", "speed": 1.0, "pitch": 0.95, "lively": 1.1, "row": 40},
    "villager_her": {"voice": "bf_lily", "speed": 1.12, "pitch": 1.03, "lively": 1.2, "row": 40},
    "villager_him": {"voice": "bm_daniel", "speed": 1.1, "pitch": 1.05, "lively": 1.2, "row": 40},
    "scout": {"voice": "am_puck", "speed": 1.05, "pitch": 1.08, "lively": 1.2, "row": 40},
    "narrator": {"voice": "bf_emma", "speed": 0.95, "pitch": 1.0, "lively": 1.05, "row": 60},
}
# A crowd: (voice, delay in ms, pitch, speed, level in dB) for each mouth.
CROWD = [
    ("bm_george", 0, 1.06, 1.0, 0.0),
    ("bm_fable", 16, 1.14, 1.02, -3.0),
    ("am_fenrir", 28, 1.02, 0.98, -4.0),
    ("bf_isabella", 10, 1.05, 1.0, -4.0),
    ("bm_lewis", 40, 1.0, 1.0, -5.0),
]

# id, who, words, phonemes in the alphabet of the model, and what differs from CAST.
LINES = [
    ("warriors_pick_1", "warriors", "Ready and steady.", "ɹˈɛdi and stˈɛdi."),
    ("warriors_pick_2", "warriors", "What do you need?", "wˌɒt də jʊ nˈiːd?"),
    ("warriors_pick_3", "warriors", "Here I stand.", "hˈɪəɹ ˌI stˈand."),
    ("warriors_march_1", "warriors", "On our way.", "ˌɒn ˌWə wˈA."),
    ("warriors_march_2", "warriors", "Boots on the road.", "bˈuːts ˌɒn ðə ɹˈQd."),
    ("warriors_attack_1", "warriors", "Shields up!", "ʃˈiːldz ˈʌp!"),
    ("warriors_attack_2", "warriors", "Stand and fight!", "stˈand and fˈIt!"),
    ("warriors_attack_3", "warriors", "Let's have them!", "lˈɛts hˈav ðˌɛm!"),
    ("warriors_run_1", "warriors", "Back we go!", "bˈak wiː ɡˈQ!"),
    ("warriors_run_2", "warriors", "Everyone back!", "ˈɛvɹiwˌʌn bˈak!"),

    ("archers_pick_1", "archers", "I see everything.", "ˌI sˈiː ˈɛvɹiθˌɪŋ."),
    ("archers_pick_2", "archers", "Bows are ready.", "bˈQz ɑː ɹˈɛdi."),
    ("archers_pick_3", "archers", "Point me at it.", "pˈYnt mˌiː ˈat ɪt."),
    ("archers_march_1", "archers", "Quick and quiet.", "kwˈɪk and kwˈIət."),
    ("archers_march_2", "archers", "A better view.", "ɐ bˈɛtə vjˈuː."),
    ("archers_attack_1", "archers", "I won't miss.", "ˌI wˈQnt mˈɪs."),
    ("archers_attack_2", "archers", "Arrows away!", "ˈaɹQz əwˈA!"),
    ("archers_attack_3", "archers", "Got them in sight.", "ɡˈɒt ðəm ɪn sˈIt."),
    ("archers_run_1", "archers", "Too close for me!", "tˈuː klˈQs fɔː mˈiː!"),
    ("archers_run_2", "archers", "Let's back off.", "lˈɛts bˈak ˈɒf."),

    ("riders_pick_1", "riders", "You want it fast?", "juː wˈɒnt ɪt fˈɑːst?"),
    ("riders_pick_2", "riders", "In the saddle!", "ˈɪn ðə sˈadᵊl!", {"speed": 0.95}),
    ("riders_pick_3", "riders", "The best are here.", "ðə bˈɛst ɑː hˈɪə."),
    ("riders_march_1", "riders", "Let's ride!", "lˈɛts ɹˈId!"),
    ("riders_march_2", "riders", "Try to keep up!", "tɹˈI tə kˈiːp ˈʌp!"),
    ("riders_attack_1", "riders", "After them!", "ˈɑːftə ðˌɛm!"),
    ("riders_attack_2", "riders", "Here we come!", "hˈɪə wiː kˈʌm!"),
    ("riders_attack_3", "riders", "Straight at them!", "stɹˈAt ˈat ðˌɛm!"),
    ("riders_run_1", "riders", "Turn the horses!", "tˈɜːn ðə hˈɔːsɪz!"),
    ("riders_run_2", "riders", "We'll be back!", "wiːl biː bˈak!"),

    ("siege_pick_1", "siege", "She's ready to roll.", "ʃiːz ɹˈɛdi tə ɹˈQl."),
    ("siege_pick_2", "siege", "She weighs a ton.", "ʃiː wˈAz ɐ tˈʌn."),
    ("siege_pick_3", "siege", "Isn't she lovely?", "ˈɪzᵊnt ʃiː lˈʌvli?"),
    ("siege_march_1", "siege", "Slow and steady.", "slˈQ and stˈɛdi."),
    ("siege_march_2", "siege", "Roll, old girl.", "ɹˈQl, ˈQld ɡˈɜːl."),
    ("siege_attack_1", "siege", "Knock it down!", "nˈɒk ɪt dˈWn!"),
    ("siege_attack_2", "siege", "Mind your ears!", "mˈInd jɔːɹ ˈɪəz!"),
    ("siege_run_1", "siege", "Pull her back!", "pˈʊl hɜː bˈak!"),
    ("siege_run_2", "siege", "Careful with her!", "kˈɛːfᵊl wɪð hˈɜː!"),

    ("army_pick_1", "army", "Yes!", "jˈɛs!"),
    ("army_pick_2", "army", "Ready!", "ɹˈɛdi!"),
    ("army_pick_3", "army", "We're here!", "wɪə hˈɪə!"),
    ("army_march_1", "army", "Forward!", "fˈɔːwəd!"),
    ("army_march_2", "army", "Off we go!", "ˈɒf wiː ɡˈQ!"),
    ("army_attack_1", "army", "Charge!", "ʧˈɑːʤ!"),
    ("army_attack_2", "army", "For the crown!", "fɔː ðə kɹˈWn!"),
    ("army_attack_3", "army", "All together!", "ˈɔːl təɡˈɛðə!"),
    ("army_run_1", "army", "Fall back!", "fˈɔːl bˈak!"),
    ("army_run_2", "army", "Back, everyone!", "bˈak, ˈɛvɹiwˌʌn!"),

    ("villagers_pick_1", "villager_her", "Hello there!", "həlˈQ ðˈɛː!"),
    ("villagers_pick_2", "villager_him", "Need a hand?", "nˈiːd ɐ hˈand?"),
    ("villagers_pick_3", "villager_her", "What shall I do?", "wˈɒt ʃal ˌI dˈuː?"),
    ("villagers_go_1", "villager_him", "On my way.", "ˌɒn mI wˈA."),
    ("villagers_go_2", "villager_her", "Right away.", "ɹˈIt əwˈA."),
    ("villagers_food_1", "villager_her", "Something tasty!", "sˈʌmθɪŋ tˈAsti!"),
    ("villagers_food_2", "villager_him", "Good, I'm hungry.", "ɡˈʊd, ˌIm hˈʌŋɡɹi."),
    ("villagers_wood_1", "villager_him", "Time to chop!", "tˈIm tə ʧˈɒp!"),
    ("villagers_wood_2", "villager_her", "Off to the trees.", "ˈɒf tə ðə tɹˈiːz."),
    ("villagers_gold_1", "villager_her", "Ooh, shiny!", "ˈuː, ʃˈIni!"),
    ("villagers_gold_2", "villager_him", "Let's dig for gold.", "lˈɛts dˈɪɡ fə ɡˈQld."),
    ("villagers_build_1", "villager_him", "Let's build it!", "lˈɛts bˈɪld ɪt!"),
    ("villagers_build_2", "villager_her", "Where's my hammer?", "wˌɛːz mI hˈamə?"),
    ("villagers_repair_1", "villager_her", "I'll fix it.", "ˌIl fˈɪks ɪt."),
    ("villagers_repair_2", "villager_him", "Good as new soon.", "ɡˈʊd az njˈuː sˈuːn."),
    ("villagers_bell_1", "villager_her", "Get inside!", "ɡˈɛt ɪnsˈId!"),
    ("villagers_bell_2", "villager_him", "Run to the hall!", "ɹˈʌn tə ðə hˈɔːl!"),

    ("scout_pick_1", "scout", "Where to?", "wˌɛɹ tˈu?"),
    ("scout_pick_2", "scout", "What's out there?", "wˌʌts ˈWt ðˈɛɹ?"),
    ("scout_sent_1", "scout", "I'll take a look!", "ˌIl tˈAk ɐ lˈʊk!"),
    ("scout_sent_2", "scout", "Back in a flash!", "bˈæk ɪn ɐ flˈæʃ!"),
    ("scout_sent_3", "scout", "Off I go!", "ˈɔf ˌI ɡˈO!"),

    ("narrator_town_attacked_1", "narrator", "Our town is under attack!", "ˌWə tˈWn ɪz ˈʌndəɹ ətˈak!"),
    ("narrator_town_attacked_2", "narrator", "Our town needs help!", "ˌWə tˈWn nˈiːdz hˈɛlp!"),
    ("narrator_villagers_attacked_1", "narrator", "Our villagers are under attack!", "ˌWə vˈɪlɪʤəz ɑːɹ ˈʌndəɹ ətˈak!"),
    ("narrator_villagers_attacked_2", "narrator", "Our villagers need help!", "ˌWə vˈɪlɪʤəz nˈiːd hˈɛlp!"),
    ("narrator_age_2_1", "narrator", "We have reached the second age.", "wiː hav ɹˈiːʧt ðə sˈɛkənd ˈAʤ."),
    ("narrator_age_3_1", "narrator", "We have reached the third age.", "wiː hav ɹˈiːʧt ðə θˈɜːd ˈAʤ."),
    ("narrator_enemy_age_1", "narrator", "The enemy has reached a new age.", "ði ˈɛnəmi haz ɹˈiːʧt ɐ njˈuː ˈAʤ."),
    ("narrator_site_open_1", "narrator", "The Sacred Site is open.", "ðə sˈAkɹɪd sˈIt ɪz ˈQpᵊn."),
    ("narrator_site_ours_1", "narrator", "We hold the Sacred Site.", "wiː hˈQld ðə sˈAkɹɪd sˈIt."),
    ("narrator_site_theirs_1", "narrator", "The enemy holds the Sacred Site.", "ði ˈɛnəmi hˈQldz ðə sˈAkɹɪd sˈIt."),
    ("narrator_site_lost_1", "narrator", "We have lost the Sacred Site.", "wiː hav lˈɒst ðə sˈAkɹɪd sˈIt."),
    ("narrator_minute_ours_1", "narrator", "One more minute, and we win.", "wˈʌn mˈɔː mˈɪnɪt, and wiː wˈɪn."),
    ("narrator_minute_theirs_1", "narrator", "One minute left to stop them!", "wˈʌn mˈɪnɪt lˈɛft tə stˈɒp ðˌɛm!"),
    ("narrator_shrine_ours_1", "narrator", "A shrine is ours.", "ɐ ʃɹˈIn ɪz ˈWəz."),
    ("narrator_homes_needed_1", "narrator", "We need more homes.", "wiː nˈiːd mˈɔː hˈQmz."),
    ("narrator_their_center_falling_1", "narrator", "Their Town Center is falling!", "ðɛː tˈWn sˈɛntəɹ ɪz fˈɔːlɪŋ!"),
    ("narrator_our_center_falling_1", "narrator", "Our Town Center is falling!", "ˌWə tˈWn sˈɛntəɹ ɪz fˈɔːlɪŋ!"),
    ("narrator_white_flag_1", "narrator", "They raise the white flag.", "ðA ɹˈAz ðə wˈIt flˈaɡ."),
    ("narrator_victory_1", "narrator", "Victory is ours!", "vˈɪktəɹi ɪz ˈWəz!"),
    ("narrator_defeat_1", "narrator", "We lost today. We will rise again.", "wiː lˈɒst tədˈA. wiː wɪl ɹˈIz əɡˈɛn."),
]

# Average level of the spoken parts in dBFS. The game turns it down from there.
LEVEL = {"narrator": -19.0, "army": -20.0}
LEVEL_PEOPLE = -20.0
PEAK = -3.0


def group_of(line_id):
    return line_id.split("_")[0]


def key_of(line_id):
    return line_id.rsplit("_", 1)[0]


# --- The model -----------------------------------------------------------------

class Kokoro:
    """The StyleTTS 2 pipeline of the model: durations, then pitch and energy,
    then the sound. Written here so that pitch can be moved between the steps."""

    def __init__(self, folder, device):
        import importlib.util
        import torch
        import transformers
        self.torch, self.device, self.folder = torch, device, pathlib.Path(folder)
        config = json.loads((self.folder / "config.json").read_text("utf-8"))
        self.vocab = config["vocab"]
        # models.py wants `munch`, a dict with dots, only for its own builder.
        sys.modules.setdefault("munch", types.SimpleNamespace(Munch=dict))
        modules = {}
        for name in ["plbert", "istftnet", "models"]:
            spec = importlib.util.spec_from_file_location(name, self.folder / "src" / (name + ".py"))
            modules[name] = sys.modules[name] = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(modules[name])
        net, size, style = modules["models"], config["hidden_dim"], config["style_dim"]
        bert = transformers.AlbertModel(transformers.AlbertConfig(vocab_size=config["n_token"], **config["plbert"]))
        self.parts = {
            "bert": bert,
            "bert_encoder": torch.nn.Linear(bert.config.hidden_size, size),
            "predictor": net.ProsodyPredictor(style_dim=style, d_hid=size, nlayers=config["n_layer"], max_dur=config["max_dur"], dropout=config["dropout"]),
            "text_encoder": net.TextEncoder(channels=size, kernel_size=config["text_encoder_kernel_size"], depth=config["n_layer"], n_symbols=config["n_token"]),
            "decoder": modules["istftnet"].Decoder(dim_in=size, style_dim=style, dim_out=config["n_mels"], **config["istftnet"]),
        }
        weights = torch.load(self.folder / "kokoro-v1_0.pth", map_location="cpu", weights_only=True)
        for name, part in self.parts.items():
            state = {key.removeprefix("module."): value for key, value in weights[name].items()}
            missing, extra = part.load_state_dict(state, strict=False)
            if [key for key in missing if "position_ids" not in key] or [key for key in extra if "position_ids" not in key]:
                raise SystemExit("%s does not fit: missing %s, extra %s" % (name, missing[:4], extra[:4]))
            part.to(device).eval()
        self.voices = {}

    def voice(self, name):
        if name not in self.voices:
            self.voices[name] = self.torch.load(self.folder / "voices" / (name + ".pt"), map_location="cpu", weights_only=True)
        return self.voices[name]

    def say(self, phonemes, voice, speed=1.0, pitch=1.0, lively=1.0, row=None, seed=7):
        torch, parts = self.torch, self.parts
        unknown = [sign for sign in phonemes if sign not in self.vocab]
        if unknown:
            raise SystemExit("not in the alphabet: %s in %s" % (unknown, phonemes))
        signs = [self.vocab[sign] for sign in phonemes]
        torch.manual_seed(seed)
        with torch.no_grad():
            tokens = torch.LongTensor([[0, *signs, 0]]).to(self.device)
            count = torch.LongTensor([tokens.shape[1]])
            mask = torch.zeros_like(tokens, dtype=torch.bool)
            look = self.voice(voice)[row if row else len(signs) - 1].to(self.device)
            timbre, manner = look[:, :128], look[:, 128:]
            text = parts["bert"](tokens, attention_mask=(~mask).int()).last_hidden_state
            text = parts["bert_encoder"](text).transpose(-1, -2)
            predictor = parts["predictor"]
            hidden = predictor.text_encoder(text, manner, count.to(self.device), mask)
            lengths, _ = predictor.lstm(hidden)
            lengths = torch.sigmoid(predictor.duration_proj(lengths)).sum(axis=-1) / speed
            lengths = torch.round(lengths).clamp(min=1).long()[0]
            steps = torch.repeat_interleave(torch.arange(len(lengths), device=self.device), lengths)
            spread = torch.nn.functional.one_hot(steps, len(lengths)).float().T[None]
            tone, force = predictor.F0Ntrain(hidden.transpose(-1, -2) @ spread, manner)
            voiced = tone > 60.0
            if voiced.any():
                middle = tone[voiced].log().mean()
                moved = torch.exp((tone.clamp(min=60.0).log() - middle) * lively + middle) * pitch
                tone = torch.where(voiced, moved, tone)
            sound = parts["text_encoder"](tokens, count.to(self.device), mask) @ spread
            wave = parts["decoder"](sound, tone, force, timbre).squeeze().float().cpu().numpy()
        heard = tone[voiced].cpu().numpy() if voiced.any() else None
        return wave, heard


# --- The sound -----------------------------------------------------------------

def db(value):
    return 20.0 * math.log10(max(float(value), 1e-9))


def windows(wave, seconds=0.02):
    import numpy as np
    size = int(RATE * seconds)
    count = max(1, len(wave) // size)
    return np.sqrt(np.mean(wave[:count * size].reshape(count, size) ** 2, axis=1) + 1e-12)


def spoken_level(wave):
    """RMS over the 20 ms windows within 20 dB of the loudest one."""
    import numpy as np
    loud = windows(wave)
    loud = loud[loud > loud.max() * 0.1]
    return db(np.sqrt(np.mean(loud ** 2)))


def trim(wave, front=0.02, end=0.06, stray=False):
    import numpy as np
    loud = windows(wave, 0.005)
    # Quieter than this against the loudest moment is breath and hiss.
    there = np.nonzero(loud > loud.max() * 10 ** (-38 / 20))[0]
    step = int(RATE * 0.005)
    first, last = there[0] * step, (there[-1] + 1) * step
    # `stray`: the model sometimes adds a click or a breath long after the last word.
    # What follows 0.15 s of quiet and is shorter than that is no word. Crowds keep
    # their echoes.
    size, still = int(RATE * 0.01), 15
    spoken = windows(wave[:last], 0.01) > loud.max() * 10 ** (-30 / 20)
    for start in range(first // size, len(spoken) - still) if stray else []:
        if spoken[:start].any() and not spoken[start:start + still].any() and spoken[start:].sum() < still:
            last = start * size
            break
    padded = np.concatenate([np.zeros(int(RATE * front)), wave, np.zeros(int(RATE * end))])
    return padded[first:last + int(RATE * (front + end))].copy()


def polish(wave, level, room=False):
    import numpy as np
    from scipy import signal
    wave = signal.sosfilt(signal.butter(2, 90, "highpass", fs=RATE, output="sos"), wave.astype(np.float64))
    if room:  # Outdoors: a few early echoes from the ground and a wall, no tail.
        dry, wave = wave, np.concatenate([wave, np.zeros(int(RATE * 0.09))])
        dull = signal.sosfilt(signal.butter(1, 3200, "lowpass", fs=RATE, output="sos"), dry)
        for delay, gain in [(0.017, 0.16), (0.031, 0.11), (0.052, 0.07), (0.079, 0.04)]:
            at = int(RATE * delay)
            wave[at:at + len(dry)] += dull * gain
    wave = trim(wave, stray=not room)
    # Light compression, 2:1 above 6 dB under the spoken level.
    wave *= 10 ** ((level - spoken_level(wave)) / 20)
    attack, release = math.exp(-1 / (RATE * 0.004)), math.exp(-1 / (RATE * 0.08))
    follow, state = np.empty(len(wave)), 0.0
    for index, value in enumerate(np.abs(wave)):
        rate = attack if value > state else release
        state = rate * state + (1 - rate) * value
        follow[index] = state
    threshold = 10 ** ((level - 3) / 20)
    wave *= np.where(follow > threshold, (np.maximum(follow, 1e-9) / threshold) ** -0.5, 1.0)
    # Level and peak together: what sticks out is bent, never cut.
    ceiling = 10 ** ((PEAK - 0.7) / 20)
    for _ in range(6):
        wave *= 10 ** ((level - spoken_level(wave)) / 20)
        knee = ceiling * 0.6
        over = np.abs(wave) > knee
        wave[over] = np.sign(wave[over]) * (knee + (ceiling - knee) * np.tanh((np.abs(wave[over]) - knee) / (ceiling - knee)))
    fade = int(RATE * 0.005)
    wave[:fade] *= np.linspace(0, 1, fade)
    wave[-fade:] *= np.linspace(1, 0, fade)
    return wave


def crowd(model, phonemes, extra):
    import numpy as np
    from scipy import signal
    mouths = []
    for index, (voice, delay, pitch, speed, gain) in enumerate(CROWD):
        wave, tone = model.say(phonemes, voice, extra.get("speed", 1.0) * speed, pitch * extra.get("pitch", 1.0), 1.25, 40, 7 + index)
        wave = trim(wave, 0.0, 0.0)
        mouths.append([wave * 10 ** ((-20 - spoken_level(wave) + gain) / 20), int(RATE * delay / 1000), tone])
    # Everybody takes about as long as the first: a word said together.
    goal = len(mouths[0][0])
    total = np.zeros(int(goal * 1.4) + RATE // 5)
    for wave, start, _ in mouths:
        size = int(min(max(goal, len(wave) * 0.85), len(wave) * 1.15))
        if abs(size - len(wave)) > RATE * 0.02:
            wave = stretch(wave, size / len(wave))
        total[start:start + len(wave)] += wave[:len(total) - start]
    return total, mouths[0][2]


def stretch(wave, factor):
    """Longer or shorter at the same pitch (overlap-add with the best fit)."""
    import numpy as np
    size, hop = 720, 360
    window = np.hanning(size)
    out = np.zeros(int(len(wave) * factor) + size)
    weight = np.zeros(len(out))
    source = np.concatenate([wave, np.zeros(size * 2)])
    last = 0
    for at in range(0, len(out) - size, hop):
        wish = min(int(at / factor), len(wave))
        best = wish
        if at:
            follow = source[last + hop:last + hop + size]
            low = max(0, wish - 240)
            fits = [float(np.dot(source[p:p + size], follow[:size])) if p + size <= len(source) else -1e9 for p in range(low, wish + 240, 8)]
            best = low + 8 * int(np.argmax(fits))
        best = min(best, len(source) - size)
        out[at:at + size] += source[best:best + size] * window
        weight[at:at + size] += window
        last = best
    return out / np.maximum(weight, 0.3)


def syllables(phonemes):
    """Vowels of the alphabet, a long or double one counts once."""
    plain = re.sub(r"[ˈˌː]", "", phonemes)
    plain = plain.replace("ɪə", "E").replace("Wə", "W").replace("Iə", "II")
    return len(re.findall(r"[EAIOQWYᵊaeiouæɑɐɒɔəɛɜɪʊʌᵻ]", plain))


def write_wave(path, wave):
    import numpy as np
    from scipy.io import wavfile
    wavfile.write(path, RATE, (np.clip(wave, -1, 1) * 32767).astype(np.int16))


def make(args):
    import numpy as np
    import torch
    out = pathlib.Path(args.out)
    (out / "wav").mkdir(parents=True, exist_ok=True)
    (out / "ogg").mkdir(exist_ok=True)
    device = "cuda" if torch.cuda.is_available() and not args.cpu else "cpu"
    if device == "cpu":
        torch.set_num_threads(2)
    model = Kokoro(args.model, device)
    facts_path = out / "facts.json"
    facts = json.loads(facts_path.read_text("utf-8")) if facts_path.exists() else {}
    for line in LINES:
        line_id, who, words, phonemes = line[:4]
        extra = line[4] if len(line) > 4 else {}
        if args.only and args.only not in line_id:
            continue
        if who == "army":
            raw, tone = crowd(model, phonemes, extra)
            cast = {"voice": " + ".join(mouth[0] for mouth in CROWD), **extra}
        else:
            cast = {**CAST[who], **({"voice": args.voice} if args.voice else {}), **extra}
            raw, tone = model.say(phonemes, cast["voice"], cast["speed"], cast["pitch"], cast["lively"], cast["row"], cast.get("seed", 7))
        level = LEVEL.get(who, LEVEL_PEOPLE)
        wave = polish(raw, level, room=who == "army")
        write_wave(out / "wav" / (line_id + ".wav"), wave)
        ogg = out / "ogg" / (line_id + ".ogg")
        subprocess.run([args.ffmpeg, "-y", "-loglevel", "error", "-i", str(out / "wav" / (line_id + ".wav")), "-map_metadata", "-1",
                        "-fflags", "+bitexact", "-flags:a", "+bitexact", "-c:a", "libvorbis", "-q:a", "3", str(ogg)], check=True)
        back = subprocess.run([args.ffmpeg, "-loglevel", "error", "-i", str(ogg), "-f", "f32le", "-ac", "1", "-ar", str(RATE), "-"], check=True, capture_output=True).stdout
        back = np.frombuffer(back, np.float32)
        spoken = len(wave) / RATE - 0.08
        facts[line_id] = {
            "words": words, "phonemes": phonemes, "who": who, **cast, "seconds": round(len(back) / RATE, 3),
            "syllables_per_second": round(syllables(phonemes) / spoken, 2),
            "pitch_hz": [round(float(np.percentile(tone, part))) for part in (10, 50, 90)] if tone is not None else [],
            "level_dbfs": round(spoken_level(back), 2), "peak_dbfs": round(db(np.abs(back).max()), 2),
            "bytes": ogg.stat().st_size, "sha256": hashlib.sha256(ogg.read_bytes()).hexdigest(),
        }
        one = facts[line_id]
        print("%-34s %.2fs %4.1f/s pitch %s level %.1f peak %.1f" % (line_id, one["seconds"], one["syllables_per_second"], one["pitch_hz"], one["level_dbfs"], one["peak_dbfs"]), flush=True)
    facts_path.write_text(json.dumps(facts, ensure_ascii=False, indent=1), "utf-8")


def plain_words(text):
    return re.sub(r"[^a-z' ]", "", text.lower().replace("-", " ").replace("centre", "center")).split()


def check(args):
    import numpy as np
    import whisperx
    out = pathlib.Path(args.out)
    facts = json.loads((out / "facts.json").read_text("utf-8"))
    options = {"download_root": args.whisper} if args.whisper else {}
    # The recogniser inside WhisperX, without its search for speech: that one
    # drops sounds as short as these.
    model = whisperx.load_model("large-v3", "cuda", compute_type="float16", language="en", **options).model
    wrong = 0
    for line_id, one in facts.items():
        if args.only and args.only not in line_id:
            continue
        sound = whisperx.load_audio(str(out / "ogg" / (line_id + ".ogg")))
        sound = np.concatenate([np.zeros(8000, np.float32), sound, np.zeros(12000, np.float32)])
        parts, _ = model.transcribe(sound, language="en", beam_size=5, temperature=0.0, word_timestamps=True, vad_filter=False, condition_on_previous_text=False)
        parts = list(parts)
        heard = " ".join(part.text.strip() for part in parts)
        sure = [word.probability for part in parts for word in part.words or []]
        one["heard"], one["sure"] = heard, round(float(np.mean(sure)), 3) if sure else 0.0
        same = plain_words(heard) == plain_words(one["words"])
        one["read_back"] = same
        wrong += not same
        print("%s %-34s %.2f  %s%s" % ("ok " if same else "NO ", line_id, one["sure"], one["words"], "" if same else "   ->  " + heard), flush=True)
    (out / "facts.json").write_text(json.dumps(facts, ensure_ascii=False, indent=1), "utf-8")
    print("not read back: %d" % wrong)


# --- Into the repository -------------------------------------------------------

def install(args):
    root = pathlib.Path(__file__).resolve().parents[2]
    out, folder = pathlib.Path(args.out), root / "assets" / "audio" / "voices"
    facts = json.loads((out / "facts.json").read_text("utf-8"))
    folder.mkdir(parents=True, exist_ok=True)
    known = [line[0] for line in LINES]
    for old in folder.glob("*.ogg"):
        if old.stem not in known:
            old.unlink()
            pathlib.Path(str(old) + ".import").unlink(missing_ok=True)
    files, bank = {}, {}
    for line_id in known:
        one = dict(facts[line_id])
        shutil.copyfile(out / "ogg" / (line_id + ".ogg"), folder / (line_id + ".ogg"))
        bank.setdefault(key_of(line_id), []).append(line_id)
        files["assets/audio/voices/%s.ogg" % line_id] = one
    manifest = {
        "license": "Apache-2.0",
        "source": {"page": SOURCE.removeprefix("https://"),  # The release check allows no new web addresses in the game.
                    "title": "Kokoro-82M v1.0", "author": "hexgrad", "revision": REVISION, "weights_sha256": WEIGHTS_SHA256, "retrieved": "2026-12-24"},
        "made_by": "tools/audio/build_voices.py",
        "processing": "mono 24 kHz; high-pass 90 Hz; trimmed to 20 ms and 60 ms; light compression; even spoken level; crowds of five voices with short outdoor echoes; Vorbis q3",
        "files": files,
    }
    (folder / "manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=1) + "\n", "utf-8")
    rows = "\n".join('\t&"%s": [%s],' % (key, ", ".join('"%s"' % line_id for line_id in ids)) for key, ids in bank.items())
    (root / "scripts" / "audio" / "voice_palette.gd").write_text('''extends RefCounted
## Written by tools/audio/build_voices.py. What can be said at which moment; the
## words of every line are in assets/audio/voices/manifest.json.

const FOLDER: String = "res://assets/audio/voices/"
const LINES: Dictionary[StringName, Array] = {
%s
}
''' % rows, "utf-8")
    print("%d lines, %.1f s, %d bytes" % (len(files), sum(one["seconds"] for one in files.values()), sum(one["bytes"] for one in files.values())))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("step", choices=["make", "check", "install"])
    parser.add_argument("--model")
    parser.add_argument("--out", required=True)
    parser.add_argument("--ffmpeg", default="ffmpeg")
    parser.add_argument("--whisper")
    parser.add_argument("--only", help="lines whose id has this in it")
    parser.add_argument("--voice", help="try another voice")
    parser.add_argument("--cpu", action="store_true")
    chosen = parser.parse_args()
    {"make": make, "check": check, "install": install}[chosen.step](chosen)
