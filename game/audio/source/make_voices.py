"""Records every line the caddie and the commentator say, into game/audio/voice.

    pip install numpy scipy requests onnxruntime kokoro-onnx && python3 game/audio/source/make_voices.py

Needs ffmpeg. The words are in this file: change them here and run it again; only new or changed
lines are recorded. It uses Kokoro, an openly licensed voice model (Apache 2.0), which runs here and
never on the phone. Its voices are made up: never tune one to sound like a real announcer.
Which line is said when is decided in caddie_voice.gd and commentary.gd.

    make_voices.py --check   listens to every recording with a speech recogniser (pip install
                             faster-whisper) and lists the ones it hears differently.
"""
import hashlib
import json
import re
import subprocess
import sys
from pathlib import Path

import numpy as np
import requests

HERE = Path(__file__).resolve().parent
OUT = HERE.parent / "voice"
TABLE = HERE.parent / "voice_lines.gd"
CACHE = Path.home() / ".cache/gyrogolf-voices"
MODEL = "https://huggingface.co/onnx-community/Kokoro-82M-v1.0-ONNX/resolve/main/"
RATE = 24000
LOUDNESS = -19.0  # LUFS
VOICES = {"caddie": ("am_michael", 1.05), "tv": ("af_heart", 1.02)}

ONES = "zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen".split()
TENS = "_ _ twenty thirty forty fifty sixty seventy eighty ninety".split()
ORDINALS = "first second third fourth fifth sixth seventh eighth ninth tenth eleventh twelfth thirteenth fourteenth fifteenth sixteenth seventeenth eighteenth".split()


def words(n: int) -> str:
    """As golfers say it: 142 is "one forty-two", 105 is "one oh five"."""
    if n < 20:
        return ONES[n]
    if n < 100:
        return TENS[n // 10] + ("-" + ONES[n % 10] if n % 10 else "")
    if n % 100 == 0:
        return ONES[n // 100] + " hundred"
    return ONES[n // 100] + (" oh " + ONES[n % 100] if n % 100 < 10 else " " + words(n % 100))


def cap(s: str) -> str:
    return s[0].upper() + s[1:]


CLUBS = {
    "DR": "driver", "3W": "three wood", "5W": "five wood", "7W": "seven wood", "9W": "nine wood",
    "2H": "two hybrid", "3H": "three hybrid", "4H": "four hybrid", "5H": "five hybrid", "6H": "six hybrid",
    "2I": "two iron", "3I": "three iron", "4I": "four iron", "5I": "five iron", "6I": "six iron", "7I": "seven iron",
    "8I": "eight iron", "9I": "nine iron", "PW": "pitching wedge", "GW": "gap wedge", "SW": "sand wedge", "LW": "lob wedge",
}
CLUB_CALLS = ["I like the {}.", "Let's go with the {}.", "That's a {} for me.", "{}. That'll do it.", "How about the {}?", "I'd hit the {} here."]

CADDIE = {
    # Facts. These may be said again whenever they are true.
    **{f"dist_{n}": [f"{cap(words(n))} to the flag."] for n in [*range(3, 251), *range(255, 651, 5)]},
    **{f"feet_{n}": [f"{cap(words(n))} feet."] for n in [*range(3, 31), *range(35, 151, 5)]},
    **{f"metres_{n}": [f"{cap(words(n))} {'metre' if n == 1 else 'metres'}."] for n in [*range(1, 31), *range(35, 51, 5)]},
    **{f"club_{id}": [f"{cap(name)}."] for id, name in CLUBS.items()},
    # Tips. The screen's aim and strength may already allow for wind and slope, so these describe
    # them and never say to aim off or hit harder.
    **{f"call_{id}": [cap(c.format(name)).replace("a eight", "an eight") for c in CLUB_CALLS] for id, name in CLUBS.items()},
    "short_putt": ["Just a short one. Firm and straight.", "Tap it home.", "Nice and simple. Knock it in.", "Short one. Keep your head still.", "You've got this one.", "Pick your spot and roll it in.", "Don't rush it. In it goes.", "Good routine, smooth stroke."],
    "tee_long": ["Good long hole, this. Make a full turn.", "Plenty of hole out there. Swing easy.", "Let's find the short grass first.", "Pick a target and commit to it.", "Nice smooth one off the tee.", "Middle of the fairway will do nicely.", "Good tempo here. No need to force it.", "Let's get this one in play."],
    "tee_short": ["Middle of the green is a good shot here.", "Take enough club and swing smooth.", "One good swing and we're putting.", "Pick your spot on the green.", "Let's just hit the green with this one.", "Good chance here. Nice and easy.", "Commit to it, and trust the number."],
    "wind_into": ["Wind's in your face on this one.", "It's into the wind, this one.", "Playing longer than it looks, into this wind.", "That breeze is right in our face.", "Into the wind here. Keep it smooth.", "The wind's hurting us on this one."],
    "wind_help": ["Wind's behind you. It'll fly.", "Helping wind here.", "The breeze is with us on this one.", "Downwind, so it'll run out a bit.", "Let the wind carry it for you.", "Wind's at our back. Enjoy it."],
    "wind_left": ["Wind's coming off the left.", "Left to right wind here.", "The breeze will push it to the right.", "Watch the wind off the left.", "That breeze wants to take it right.", "There's a breeze across us, off the left."],
    "wind_right": ["Wind's coming off the right.", "Right to left wind here.", "The breeze will push it to the left.", "Watch the wind off the right.", "That breeze wants to take it left.", "There's a breeze across us, off the right."],
    "uphill": ["It's uphill, so it plays a bit longer.", "Playing uphill here.", "The green's above us on this one.", "Uphill all the way to this one.", "That climb will cost you a few steps.", "It's a climb up to this green."],
    "downhill": ["It's downhill, so it plays a bit shorter.", "Playing downhill here.", "The green's sitting down below us.", "It drops away from us, all the way down.", "Downhill shot. It'll carry further than you think.", "We're well above the green here."],
    "lie_bunker": ["Hit the sand first and keep swinging.", "We're in the sand. Get it out, first and foremost.", "Open it up and splash it out.", "Bunker shot. Don't stop at the ball.", "Commit to it, right through the sand.", "Plenty of speed through the sand."],
    "lie_rough": ["It's in the rough, so it might come out hot.", "Grip it a little firmer out of this grass.", "The rough will grab the club a bit.", "Not the best lie, but we can work with it.", "It's sitting down a little in this rough.", "Hit down on it to get it out of the grass."],
    "lie_deep": ["That's thick stuff. Just get it back in play.", "It's buried in there. Take your medicine.", "Heavy grass here. Let's just get it out.", "Don't be a hero from this lie.", "Tough lie, this. Safe shot's the smart one."],
    "lie_trees": ["Find a gap and get back to the fairway.", "We're in the trees. Play it safe.", "Keep it low and get it out of here.", "Look for the easy way out.", "No need for a miracle. Just punch it out."],
    "lie_path": ["You're on the path. Pick it clean.", "Hard ground here, so catch the ball first.", "Off the path. Nice clean strike."],
    "putt_up": ["It's uphill, so it'll be slow.", "Uphill putt. Nice and solid.", "Up the hill, this one.", "It's slow up this slope.", "It climbs to the hole.", "Uphill. That's the side you want to be on."],
    "putt_down": ["It's downhill, so it'll be quick.", "Downhill putt. Easy does it.", "Quick down here. Nice and smooth.", "Down the slope, this one.", "It'll run away from you if you hit it hard.", "Downhill. Let it trickle down there."],
    "break_right": ["It moves left to right.", "This'll break to the right.", "Left to right, this one.", "It falls away to the right.", "Expect it to drift right.", "It'll slide off to the right at the end."],
    "break_left": ["It moves right to left.", "This'll break to the left.", "Right to left, this one.", "It falls away to the left.", "Expect it to drift left.", "It'll slide off to the left at the end."],
    "straight": ["Looks pretty straight to me.", "I don't see much in it. Straight putt.", "Right at the middle.", "Straight in. Trust it.", "Nothing tricky here. Aim at the hole.", "Straight as you like."],
    # Reactions, for when the commentator is off.
    "good": ["Great shot!", "That'll play.", "Love it.", "Now that's a golf swing.", "Beautiful. Well done.", "That's exactly what we wanted.", "You flushed that one.", "Nice one!", "Can't ask for more than that.", "Pure. Do that again."],
    "poor": ["Shake it off. On to the next one.", "Forget that one. We're fine.", "That happens. Let's go find it.", "No harm done. Stay patient.", "Not your best, but we'll recover.", "Breathe. Next one's a good one.", "Plenty of golf left.", "Let it go. We've got another shot."],
    "in_good": ["Under par! That's what I'm talking about!", "Get in there! What a score!", "Yes! Under par. Love that.", "Fantastic! Put it on the card.", "That's how you play a golf hole!", "Now we're rolling!"],
    "in_par": ["Solid par. I'll take that.", "Par. Nicely done.", "That's a good par. On we go.", "Par's never a bad score.", "Good hole. Steady as she goes."],
    "in_over": ["In it goes. We'll get it back.", "Okay, that's done. Next hole.", "Write it down and move on.", "We'll make that up somewhere.", "New hole, fresh start.", "That's golf. Chin up."],
    "ace": ["It's in! A hole in one! Are you kidding me?", "Hole in one! I've never seen anything like it!"],
}

TV = {
    # Facts.
    **{f"hole_{n}_{par}": [f"The {ORDINALS[n - 1]}. A par {ONES[par]}."] for n in range(1, 19) for par in (3, 4, 5)},
    **{f"par_{par}": [f"A par {ONES[par]}."] for par in (3, 4, 5, 6)},
    "to_par_0": ["Level par for the round."],
    **{f"to_par_m{n}": [f"{cap(words(n))} under par for the round."] for n in range(1, 16)},
    **{f"to_par_{n}": [f"{cap(words(n))} over par for the round."] for n in range(1, 37)},
    "level": ["All level at the top.", "Nothing between the leaders.", "It's all square at the top of the card.", "They can't be separated at the moment.", "Still level. This is a good contest."],
    # The round.
    "welcome": ["Hello, and welcome to the golf course.", "Welcome along. It's a fine day to be playing golf.", "Good to have you with us for this round.", "Hello again, everyone. We're ready to go.", "Welcome back to the golf. Let's get under way."],
    "sky_rain": ["Umbrellas are up. It's a wet one out there.", "The rain's coming down, and that will slow everything up.", "Not the driest day we've had out here."],
    "sky_wind": ["The wind is really blowing today, and that will test everyone.", "Hold on to your hats. It's very breezy out there.", "It's a proper wind today. Club choice will be everything."],
    "sky_cold": ["It's a cold one. The ball won't travel as far today.", "Wrap up warm. There's a real chill in the air."],
    "sky_night": ["The light has gone, but the golf goes on.", "Golf after dark. This should be interesting."],
    "sky_fine": ["Conditions are just about perfect.", "You couldn't ask for a nicer day for it.", "There's not much wind to speak of. Scoring could be good.", "Lovely conditions out there."],
    "sky_storm": ["There's thunder about, and it's dramatic out there.", "Dark skies overhead. What a setting for golf."],
    "last_hole": ["And so to the final hole.", "This is it. The last hole of the round.", "One more to play.", "We've reached the closing hole.", "Just the one hole left now."],
    "halfway": ["That's the halfway point.", "We're at the turn.", "Halfway home."],
    "over_good": ["And that completes a wonderful round of golf.", "What a round that was. Very well played indeed.", "A round to remember. Congratulations."],
    "over": ["And that's the end of the round. Thank you for joining us.", "That brings our round to a close. Until next time.", "So the round is complete. It's been good to have your company."],
    "over_winner": ["We have a winner! Well played, everyone.", "And that settles it. Congratulations to our winner.", "It's all over, and what a contest it's been."],
    "over_tied": ["It finishes all level. Nobody deserved to lose that one.", "And after all that, they can't be separated."],
    # While the ball is in the air.
    "air_flag": ["Oh, this is right at the flag.", "This looks very good.", "That's never left the pin.", "Oh, be good. Be as good as you look.", "This could be special.", "It's all over the flag, this one.", "What a line that's on.", "Watch this one.", "Oh, I like the look of this.", "This is tracking beautifully."],
    "air_drive": ["That's a lovely strike.", "Oh, that's been hit beautifully.", "Straight down the middle.", "That's well away.", "Absolutely crushed.", "What a sound that made.", "That's a very good looking golf shot.", "Right out of the middle of the club.", "Nicely struck.", "And that's set off on a perfect line.", "There's nothing wrong with that one."],
    "air_right": ["That's drifting right.", "It's leaking out to the right.", "Oh, that's started right, and it's staying right.", "This is heading off to the right.", "A bit of a push, that one.", "That one's gone right.", "Right of where it was meant to go.", "Come back. Come back left."],
    "air_left": ["That's going left.", "It's turning over to the left.", "Oh, that's started left, and it's staying left.", "This is heading off to the left.", "That's been pulled a little.", "That one's gone left.", "Left of where it was meant to go.", "Come back. Come back right."],
    "air_mishit": ["That's not out of the middle.", "Oh, that didn't sound right.", "A bit thin, that one.", "Not the cleanest of strikes.", "That's come off the toe, I think.", "Not quite the contact that was needed."],
    "air_trouble": ["There could be trouble here.", "Oh dear. This doesn't look good.", "I don't like the look of this one.", "This might need some luck.", "Careful. There's danger over there.", "Oh, that's looking for trouble."],
    # Where it finished.
    "fairway": ["And that's found the fairway.", "Perfect position from there.", "That's in the short grass.", "Fairway hit. Exactly what was needed.", "A very tidy tee shot.", "That will do very nicely.", "Couldn't have placed it better by hand.", "Splits the fairway.", "That leaves a good look at the green.", "Safely on the fairway.", "Very nicely positioned.", "Job done off the tee."],
    "big_drive": ["That is a huge drive!", "Goodness me, that's gone a long way.", "What a hit! That's miles down there.", "An enormous tee shot.", "That's an awfully long way from home.", "Tremendous power."],
    "advance": ["That moves it along nicely.", "A sensible play.", "Back in good shape.", "That sets up the next one.", "Good position from here.", "Sensible golf, that."],
    "stiff": ["Oh, that is magnificent! Right beside the hole.", "What a shot! That's stone dead.", "Brilliant! That's a tap-in from there.", "That is as good as it gets.", "Superb! You could hardly throw it closer.", "Oh, that's a beauty! Inches away."],
    "close": ["That's a lovely shot. A real chance from there.", "Very close indeed.", "Excellent. That's a proper chance.", "That's going to leave a very makeable putt.", "Terrific approach.", "Beautifully judged.", "That's snuggled up nicely.", "A top class golf shot."],
    "green": ["On the green, with some work to do.", "That's safely on the putting surface.", "On the dance floor.", "Finds the green. Two putts from there.", "That's holding the green.", "On in good order.", "It's on, but it's a long way from the hole.", "The green's been found.", "Nothing wrong with that. On the green."],
    "chip_close": ["A lovely touch.", "That's a delicate little shot, and played perfectly.", "Wonderful hands.", "Beautifully played from there.", "That should save the day.", "Up and down is very much on."],
    "bunker": ["And that's found the sand.", "Into the bunker.", "That's in the trap.", "Sandy trouble there.", "Oh, it's caught the bunker.", "There's a bunker shot coming up.", "The sand has swallowed that one.", "That bunker is there for a reason."],
    "sand_out": ["Out of the sand, and well played.", "Splashed out nicely.", "That's a good escape.", "Got it out. That's the main thing."],
    "rough": ["That's just run into the rough.", "It's in the longer grass.", "The rough will make the next one harder.", "Just off the short grass.", "That's missed the fairway.", "Into the rough it goes.", "Not ideal, but playable from there.", "A little wayward, that one.", "It's trickled into the rough."],
    "deep": ["That's deep in the long grass.", "That's a nasty place to be.", "Good luck finding a decent lie in there.", "That's buried itself.", "Oh, that's thick in there."],
    "trees": ["That's in the trees.", "It's gone in among the timber.", "There'll be some creativity needed from there.", "Into the woods.", "That's rattled around in the trees.", "Branches everywhere in there."],
    "path": ["It's finished on the path, of all places.", "On the cart path. That's an odd one."],
    "fringe": ["That's just off the edge of the green.", "On the fringe. Not a bad spot.", "Just short of the putting surface, by a whisker.", "It's on the collar of the green."],
    "water": ["Oh no. That's in the water.", "Splash! That's gone.", "And that's found a watery grave.", "It's wet, I'm afraid.", "The water claims another one.", "Oh, that's a costly mistake. In the water.", "Into the drink."],
    "out": ["That's out of bounds.", "Oh dear, that's gone off the property.", "Out of bounds, and that will hurt.", "That one's left the course altogether.", "Beyond the boundary. A real setback."],
    "picked_up": ["And that's a pick-up. On to the next.", "Sometimes that's the wise decision.", "That ball's going in the pocket."],
    "drop": ["Taking the penalty, and dropping out of trouble.", "That's unplayable, so there's a drop to come.", "A sensible drop."],
    "gimme": ["That's good. Pick it up.", "Close enough. That one's given.", "No need to putt that.", "And that will be conceded.", "Nobody will ask for that one to be holed."],
    # Putts.
    "putt_short": ["Never got there.", "Short. It needed a bit more.", "That's come up shy.", "Oh, hit it! Just didn't have the legs.", "Left out in front.", "A little timid, that one."],
    "putt_past": ["That's run on past the hole.", "Too much on that one.", "There's still some work to do coming back.", "Oh, that's got away a little.", "Good pace it was not.", "That's gone racing by."],
    "putt_near": ["So close!", "Just slides by.", "Oh, how did that stay out?", "That was a very good effort.", "Inches away.", "That's just burned the edge.", "It wouldn't drop.", "That should be a formality from there.", "Nicely lagged up there."],
    "long_putt": ["What a putt! All the way across the green!", "It's in! From way downtown!", "Oh, that is sensational! Right in the heart.", "You don't see many of those go in!", "From long range, and it never looked like missing!"],
    "holed_out": ["It's gone in! From off the green!", "Would you believe it? Straight into the hole!", "Oh my word! It's holed!", "That's in the hole! What a moment!"],
    # Scores.
    "ace": ["It's in the hole! A hole in one! Absolutely unbelievable!", "A hole in one! Oh, that is extraordinary!", "Hole in one! You could play a lifetime and never see that!"],
    "albatross": ["An albatross! One of the rarest things in golf!", "Three under par on one hole! Incredible!"],
    "eagle": ["An eagle! Simply outstanding.", "That's an eagle! What a hole of golf.", "Eagle! That changes everything.", "Two shots picked up in one go. Eagle!"],
    "birdie": ["Birdie! Beautifully done.", "In it goes, for a birdie.", "That's a birdie. Super golf.", "And that's one back. Birdie!", "Birdie! That was never in doubt.", "Straight in the middle for birdie.", "A very well made birdie.", "There's the birdie."],
    "par": ["And that's a par.", "Safely in for par.", "A solid par there.", "In it goes. Par.", "No dramas. That's a par.", "Par saved, and on we go.", "A good, steady par.", "Par. Nothing wrong with that.", "And the par putt drops."],
    "bogey": ["That's a bogey.", "One dropped there.", "Bogey, and a shot gone.", "A shot slips away.", "In for a bogey.", "Only a bogey. No great harm done.", "That one goes down as a bogey."],
    "double": ["A double bogey. That stings.", "Two shots gone there.", "That's a double. One to forget.", "Double bogey, and that's a setback."],
    "worse": ["That's one to forget.", "Well, at least that hole is over.", "The scorecard won't be framed for that one.", "A difficult hole, that. Time to regroup.", "We'll say no more about that one."],
}
LINES = {"caddie": CADDIE, "tv": TV}


def files():
    for speaker, families in LINES.items():
        for family, takes in families.items():
            for i, text in enumerate(takes, 1):
                yield speaker, family, f"{speaker}_{family}_{i}", text


def get(name: str) -> Path:
    path = CACHE / name
    if not path.exists():
        path.parent.mkdir(parents=True, exist_ok=True)
        r = requests.get(MODEL + name, timeout=300)
        r.raise_for_status()
        path.write_bytes(r.content)
    return path


def record() -> None:
    import onnxruntime
    from kokoro_onnx.tokenizer import Tokenizer

    vocab = json.loads(get("tokenizer.json").read_text())["model"]["vocab"]
    phonemes = Tokenizer()
    model = onnxruntime.InferenceSession(str(get("onnx/model.onnx")))
    styles = {s: np.fromfile(get(f"voices/{v}.bin"), np.float32).reshape(-1, 1, 256) for s, (v, _) in VOICES.items()}
    made_path = CACHE / "made.json"
    made = json.loads(made_path.read_text()) if made_path.exists() else {}
    OUT.mkdir(exist_ok=True)
    wanted = set()
    for speaker, _, name, text in files():
        voice, speed = VOICES[speaker]
        path = OUT / f"{name}.ogg"
        wanted.add(path.name)
        key = hashlib.sha256(f"{voice} {speed} {LOUDNESS} {text}".encode()).hexdigest()
        if path.exists() and made.get(name) == key:
            continue
        spoken = phonemes.phonemize(text, "en-gb" if voice[0] == "b" else "en-us")
        ids = [vocab[c] for c in spoken if c in vocab]
        sound = model.run(None, {
            "input_ids": np.array([[0, *ids, 0]], np.int64), "style": styles[speaker][len(ids)], "speed": np.array([speed], np.float32),
        })[0].ravel()
        save(sound, path)
        made[name] = key
        made_path.write_text(json.dumps(made))
        print(name, text, flush=True)
    for old in OUT.glob("*.ogg*"):
        if old.name.removesuffix(".import") not in wanted:
            old.unlink()
    write_table()


def save(sound: np.ndarray, path: Path) -> None:
    """Trims the silence, evens out the loudness and squeezes it to about 5 kB a second."""
    loud = np.flatnonzero(np.abs(sound) > 0.01 * np.abs(sound).max())
    sound = sound[max(loud[0] - int(0.03 * RATE), 0):loud[-1] + int(0.12 * RATE)].copy()
    fade = int(0.02 * RATE)
    sound[-fade:] *= np.linspace(1, 0, fade)
    raw = sound.astype(np.float32).tobytes()
    source = ["ffmpeg", "-v", "info", "-f", "f32le", "-ar", str(RATE), "-ac", "1", "-i", "-"]
    # Short lines are repeated for the meter, which needs three seconds to judge.
    heard = subprocess.run([*source, "-af", "aloop=loop=3:size=2000000,ebur128", "-f", "null", "-"], input=raw, capture_output=True, check=True).stderr.decode()
    gain = LOUDNESS - float(re.findall(r"I:\s+(-?[\d.]+) LUFS", heard)[-1])
    subprocess.run([*source[:2], "error", "-y", *source[3:], "-af", f"volume={gain}dB,alimiter=limit=0.89:level=false", "-c:a", "libvorbis", "-q:a", "2", str(path)], input=raw, check=True)


def write_table() -> None:
    rows = "".join(f'\t&"{s}_{family}": {len(takes)},\n' for s, families in LINES.items() for family, takes in families.items())
    TABLE.write_text(
        "class_name VoiceLines\n## Made by source/make_voices.py, which holds the words. Don't edit.\n\n"
        "## Line -> how many ways of saying it there are.\n"
        f"const TAKES: Dictionary[StringName, int] = {{\n{rows}}}\n")


def check() -> None:
    from concurrent.futures import ThreadPoolExecutor

    from faster_whisper import WhisperModel

    ear = WhisperModel("small.en", device="cpu", compute_type="int8", cpu_threads=1, num_workers=4)

    def plain(s: str) -> str:
        return re.sub(r"[^a-z]", "", s.lower().replace("meter", "metre"))

    def listen(item):
        _, _, name, text = item
        raw = subprocess.run(["ffmpeg", "-v", "error", "-i", str(OUT / f"{name}.ogg"), "-f", "f32le", "-ar", "16000", "-"], capture_output=True, check=True).stdout
        heard = "".join(s.text for s in ear.transcribe(np.frombuffer(raw, np.float32), beam_size=1, language="en")[0]).strip()
        spelled = re.sub(r"\d+", lambda m: words(int(m[0])) if int(m[0]) < 1000 else m[0], heard)
        same = plain(spelled) == plain(text)
        if not same:
            print(f"{name}: {text!r} heard as {heard!r}", flush=True)
        return same

    only = sys.argv[2] if len(sys.argv) > 2 else ""
    items = [f for f in files() if only in f[2]]
    with ThreadPoolExecutor(4) as pool:
        results = list(pool.map(listen, items))
    print(f"{sum(results)} of {len(results)} heard exactly")


if __name__ == "__main__":
    check() if "--check" in sys.argv else record()
