# Cozinha de Pedra · 29:47 · reference v1

The [5,877-word transcript](../experiments/transcription_benchmarks/references/cozinha-de-pedra-v1.json) is an **estimated reference** for the [full lecture](https://www.youtube.com/watch?v=QSdh8Gj0mEg). The first 988 words are the user's [ten reviewed sections](../experiments/transcription_benchmarks/references/5min-human.json) verbatim. The other 4,889 words are a model-assisted reconstruction. Scores against this version can favor Ultra, which provided the initial draft and timestamps. Use the separate five-minute test for human-reviewed WER.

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
