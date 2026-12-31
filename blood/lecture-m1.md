# Cozinha de Pedra · 29:47 · reference v1

The [5,877-word transcript](../experiments/transcription_benchmarks/references/cozinha-de-pedra-v1.json) is an **estimated reference** for the [full lecture](https://www.youtube.com/watch?v=QSdh8Gj0mEg). The first 988 words are the user's [ten reviewed sections](../experiments/transcription_benchmarks/references/5min-human.json) verbatim. The other 4,889 words are a model-assisted reconstruction. Scores against this version can favor Ultra, which provided the initial draft and timestamps. Use the separate five-minute test for human-reviewed WER.

## M1 comparison · 2026-12-30

See the [memory reruns](lecture-memory-m1.md) for peak physical footprint, wall time and real-time factors measured together for every local lecture engine, including Instant STT. Earlier timings below keep their original conditions.

All eight texts span the same lecture. A lower estimated WER means closer agreement with v1. The first five minutes were reviewed from an Ultra draft, and Ultra also supplied the draft for the remainder. These results alone cannot establish an independent model ranking.

| Engine | Words | Edits / 5,877 | Estimated WER | Edits in aligned opening / 988 |
| --- | ---: | ---: | ---: | ---: |
| Ultra Metal FP16 | 5,849 | 189 | 3.22% | 38 |
| Ultra Metal Q4 compact | 5,830 | 220 | 3.74% | 44 |
| Parakeet v3 INT8 ONNX (4 lanes) | 5,855 | 367 | 6.24% | 87 |
| TinyASR PT continuous helper | 5,806 | 451 | 7.67% | 79 |
| Fast Transcript TinyASR PT batch | 5,803 | 457 | 7.78% | 75 |
| Fast Transcript TinyASR PT streaming | 5,771 | 506 | 8.61% | 100 |
| Instant STT TinyASR WebGPU | 5,757 | 509 | 8.66% | 90 |
| YouTube automatic PT captions | 5,774 | 510 | 8.68% | 85 |

### Full CLI · paired Ultra runs on AC

Each of the four rounds used eight lanes at `5409536`. The timer spans process launch through exit. Peak memory is the sampled simultaneous physical footprint of the process tree.

| Model | Median wall | Real time | Peak MiB |
| --- | ---: | ---: | ---: |
| Ultra Metal FP16 | 19.821 s | 90.19× | 2,093.3 |
| Ultra Metal Q4 compact | 21.476 s | 83.24× | 488.7 |

### Full CLI · TinyASR on battery

The [three paired rounds](file-models-m1-extended.jsonl) used the same app build at `89c00c3` through process exit. These runs did not sample memory.

| Mode | Median wall | Real time |
| --- | ---: | ---: |
| Batch | 17.90 s | 99.85× |
| Streaming | 26.66 s | 67.06× |

### Separate timing records

- Native batch on AC at `89c00c3` took 19.021 s (93.98×) from launch to exit, median of three runs.
- Instant STT at `b44c8b2` took 8.537 s (209.39×) from file selection to completed browser text, median of three runs. Chrome was already running. This excludes export and browser startup.
- The four-lane ONNX result below is a single run with concurrent CPU work. Memory was not sampled for these three settings.

The [eight-way matrix](lecture-m1.json) records word edit counts between outputs without assuming either is correct. FP16 and Q4 differ by 103 edits. Instant STT and native batch differ by 305 edits despite using the same Portuguese pack. Native batch is 52 edits closer to v1. The three-edit gap between streaming and Instant STT is too small to interpret as an accuracy win.

ONNX took **140.77 s (12.70×)** in one end-to-end run at `1a7dfef`. The TinyASR continuous helper was also using the CPU for the first 39 seconds. The wall time includes 2.15 s of loading and 138.27 s of transcription. Repeated trials above use medians.

Historical medians come only from groups matching both the full WAV and exact replayed text by SHA-256. The [paired Ultra](ultra-m1/paired.md), [AC browser and native batch](instant-stt-m1.md), and [battery streaming](README.md#tinyasr-and-whisper-on-the-m1) tests used different conditions. No historical median is assigned to the other three sources. The opening counts use the full-file alignment cut at reference word 988. They can differ from running the five-minute file separately.

### Reproduction

From this directory, use the kit WAV and the CLI at `1e8ecf4` with eight lanes for Ultra, once per weight set. TinyASR PT uses default batch or `--stream`. The continuous helper takes one JSON request for the entire file. ONNX used four lanes at `1a7dfef`. For the browser, follow the [Instant STT replay](instant-stt-m1.md#replay). The auto-caption control uses the last line of each Portuguese original WebVTT cue, removing markup, empty lines and music labels. Each full commit, output hash and associated timing source is recorded in the matrix where available.

For a CLI result, run the following outside the timing window.

```sh
python3 score.py ../experiments/transcription_benchmarks/references/cozinha-de-pedra-v1.json < result.json
```

The scorer lowercases and removes Unicode punctuation before splitting on whitespace. It retains accents, repetitions and differences in number formatting. The matrix uses RapidFuzz 4.0.1 Levenshtein distance on the same word lists. For each pair, use unit costs for insertion, deletion and substitution. The opening uses the full alignment, assigning insertions to the following reference token. No cut is optimized to minimize the opening error. The first 300.032 s contain human-reviewed text, while the complete recording uses `estimated_wer` with a pinned reference hash.

## How to review it

The M1 runs used the 1,787.58825 s kit WAV identified in the JSON. The reviewed clip is a slightly different encode of the opening. It ends with “Tomo caldo de ossos.” The full-file decoder crosses that boundary. The next words in v1 are “Há três anos”, so the clause is counted once. Times after 300.032 s are approximate speech boundaries. Music and silent gaps have no text.

I aligned the Ultra Metal FP16 draft with Parakeet v3 INT8 ONNX, TinyASR PT (one continuous input) and Portuguese YouTube auto-captions. I compared Q4 separately because it shares the Ultra model. I reviewed disagreements in context, consulting the original sales script and selected frames of the published video. The script can supply names and terminology but also contains lines absent from the recording. The language and repetitions of the speech take precedence. There was no independent listening pass over the full recording.

The draft changed in 106 of the 371 estimated segments, including punctuation. A `screen_s` value points to supporting text on screen, which can differ from what was said. For example, the [course slide](https://www.youtube.com/watch?v=QSdh8Gj0mEg&t=1330s) shows M.A.P., the [message at 28:20](https://www.youtube.com/watch?v=QSdh8Gj0mEg&t=1700s) shows “prótese mamária” and the [last testimonial](https://www.youtube.com/watch?v=QSdh8Gj0mEg&t=1752s) shows “butiás do bolso”. No word was accepted solely from lip movements.

The 21 entries with `check` are priorities for a listening pass. Other estimates may also contain errors. Preserve v1 and publish corrections under a new version so the scores remain reproducible.

## Review queue

| Video | Current reading | What to verify |
| --- | --- | --- |
| [5:51](https://www.youtube.com/watch?v=QSdh8Gj0mEg&t=351s) | Não é que esse negócio faz sentido? | Não é que / como é que |
| [6:18](https://www.youtube.com/watch?v=QSdh8Gj0mEg&t=378s) | Meses depois, aconteceu uma coisa muito forte para mim. | Meses / mês |
| [7:13](https://www.youtube.com/watch?v=QSdh8Gj0mEg&t=433s) | E na época, essa dieta era muito ousada e as pessoas achavam que comer muita carne ia me matar, ou então eu ia... | ia me matar / matava |
| [7:59](https://www.youtube.com/watch?v=QSdh8Gj0mEg&t=479s) | Eu tinha voltado para casa dos meus pais e me sentia assim, meio que literalmente no fundo do poço. | dos meus pais / os meus pais |
| [9:44](https://www.youtube.com/watch?v=QSdh8Gj0mEg&t=584s) | Me fazia de doida e esperava ela esquecer essa história porque eu não podia nem pensar na ideia de fazer essa receita maldita. | Pode haver uma pergunta curta antes de “me fazia de doida”. |
| [11:33](https://www.youtube.com/watch?v=QSdh8Gj0mEg&t=693s) | Na verdade é que definitivamente eu deixei de ser a rainha do açúcar e do glúten pra mim e me tornei dos ossos, que era o principal assunto da minha vida, eu não parava de falar nisso e isso virou uma coisa que | Possível hesitação após “glúten” e dúvida entre “paro” e “parava”. |
| [13:01](https://www.youtube.com/watch?v=QSdh8Gj0mEg&t=781s) | Bom, posso dizer que são dois erros graves ante um só, mas acho que um deles é o mais grave porque na minha opinião foi o que impediu que eu fizesse a receita. | ante um só / em um só |
| [13:45](https://www.youtube.com/watch?v=QSdh8Gj0mEg&t=825s) | Quanto aos ingredientes, isso nos leva ao segundo mito. | Quanto aos ingredientes / quantos ingredientes |
| [14:39](https://www.youtube.com/watch?v=QSdh8Gj0mEg&t=879s) | Coxinha congelada, eu sempre compro esses sacos de coxinha congelada e faço na janta. | coxinha / coxa |
| [15:01](https://www.youtube.com/watch?v=QSdh8Gj0mEg&t=901s) | Isso aqui eu até poderia colocar como um dos erros, um dos mitos, mas eu não coloquei aqui para não fazer alarde. | alarde / a live |
| [17:21](https://www.youtube.com/watch?v=QSdh8Gj0mEg&t=1041s) | Muitas pessoas acham que não gostam, mas é que na verdade elas não gostam desse tipo de preparo e não do caldo em si. | do caldo em si / algo em si |
| [18:24](https://www.youtube.com/watch?v=QSdh8Gj0mEg&t=1104s) | separavam o coxão mole, o patinho, o filé mignon, a picanha e colocava tudo o resto fora. | Possível reinício de “caçavam” na fronteira do bloco. |
| [21:10](https://www.youtube.com/watch?v=QSdh8Gj0mEg&t=1270s) | Aí elas tomavam caldo de ossos para inflamar e o açúcar ia lá inflamava. | inflamar / desinflamar na segunda ocorrência. Preservada a leitura mais frequente. |
| [22:31](https://www.youtube.com/watch?v=QSdh8Gj0mEg&t=1351s) | tem a nossa pasta chamada Bolsa de Ferramentas, onde tem todo o material organizado, didático do curso, bonitinho. | pasta / asta |
| [23:52](https://www.youtube.com/watch?v=QSdh8Gj0mEg&t=1432s) | Dada Malu. | Dada Malu / obrigada, Malu |
| [24:13](https://www.youtube.com/watch?v=QSdh8Gj0mEg&t=1453s) | Assim é possível improvisar com o que tem em casa mesmo. | possível / impossível. O roteiro diz possível, o áudio deve ser conferido. |
| [24:17](https://www.youtube.com/watch?v=QSdh8Gj0mEg&t=1457s) | procurando inspirações em outro lugar. | Possível repetição de “ficar” no corte. |
| [25:23](https://www.youtube.com/watch?v=QSdh8Gj0mEg&t=1523s) | Seja ossos novos, seja ossos de reaproveitamento de algumas receitas, como fazer misturas, quais os equipamentos necessários, todos os cuidados necessários para não ter dor de cabeça na cozinha. | quais os / com esses |
| [25:38](https://www.youtube.com/watch?v=QSdh8Gj0mEg&t=1538s) | qualidade, aprende a multiplicar a tua receita preferida e no mínimo cinco e as possibilidades culinárias entre elas, que é líquido, cremoso, gelatina, mousse, gelo, sorvete, são receitas infinitas. | aprende / aprendi |
| [27:49](https://www.youtube.com/watch?v=QSdh8Gj0mEg&t=1669s) | Vai tomar caldo de ossos, minha filha. | caldo de ossos / caldo |
| [29:21](https://www.youtube.com/watch?v=QSdh8Gj0mEg&t=1761s) | de modo simples e sem frescura, criar tantas receitas que vai ser capaz de tomar caldo de ossos todos os dias sem nunca enjoar, clica nesse link abaixo e entra nessa turma. | criar / terá tantas receitas |
