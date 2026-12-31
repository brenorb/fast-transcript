from copy import deepcopy
from scripts.benchmark_speaker_edges import edge_candidate, shadow


def turn(a, b, voice="A"):
    return dict(start_s=a, end_s=b, speaker=voice)


def test_only_one_supported_voice_can_fill_short_edges():
    cue = turn(0, 5, None)
    voice = [turn(.2, 2), turn(3, 4.5)]
    assert edge_candidate(cue, voice) == "A"
    for invalid in ([], voice + [turn(.4, .5, "B")], [turn(.4, 5)], [turn(0, 4)],
                    [turn(0, 1), turn(2.9, 5)], [turn(.2, 1.6)] * 3 + [turn(3.3, 4.3)]):
        assert edge_candidate(cue, invalid) is None


def test_shadow_never_rewrites_the_original_or_guesses_across_tracks():
    cues = [turn(0, 3, "Speaker 2"), turn(3, 5, None), turn(6, 8, None)]
    doc = dict(conversation=dict(segments=cues),
               timeline=dict(records=[dict(source_id="system", cues=cues),
                                      dict(source_id="microphone", cues=cues[2:])]))
    original = deepcopy(doc)
    projected = shadow(doc, [turn(0, 8, "Speaker 1")])
    assert [s["speaker"] for s in projected["segments"]] == ["Speaker 2", "Speaker 2", None]
    assert doc == original
    assert shadow(doc, [turn(3, 8)]) == original["conversation"]
