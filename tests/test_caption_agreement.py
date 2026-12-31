from scripts.benchmark_caption_agreement import caption_text


def test_caption_text_omits_header_numbering_tags_and_timing():
    vtt = """WEBVTT
Language: pt

1
00:00:00.500 --> 00:00:01.000 align:start
<c>Não</c> &amp; sim.

00:00:02.500 --> 00:00:04.000
<00:00:02.501>Olá,
mundo!
"""
    assert caption_text(vtt) == "Não & sim. Olá, mundo!"
    assert caption_text("WEBVTT\n\nNOTE no text") == ""
