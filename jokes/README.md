# EHKOAI joke references

[Browse the 1,000 ranked entries](top-1000.json). Each record includes a rank, historical Reddit score and post ID, a short English joke, a format and topic tags.

## Sources and ranking

- Text from [CleanComedy English by gorovuha and contributors](https://github.com/gorovuha/CleanComedy/blob/251588d5dda625966b1fd51a84e40d9404637491/english/clean_comedy_en.csv), licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). See [LICENSE.txt](LICENSE.txt). EHKOAI normalized whitespace, selected and reordered entries, and added metadata. The collection retains CC BY 4.0.
- Historical post IDs and scores from [Taivo Pungas's joke dataset](https://github.com/taivop/joke-dataset/tree/633965537d15d46adb5ab064806cddc681406d69). Match the normalized CleanComedy text against each post's title and body. Keep the highest scoring match for duplicates.
- Eligible entries have a positive score, 24 to 160 characters, at least one supported topic, and pass automated screening. Rank by score, break ties by post ID and take the top 1,000. This ranks eligible entries in a historical sample. Screening and popularity are imperfect indicators of taste.

## App behavior

Random jokes can display short entries selected by holiday and personality from a reviewed subset of the online collection. EHKOAI also searches icanhazdadjoke.com with preset holiday and style terms. It checks for a combined match, then style, then holiday. It normalizes spacing, capitalization and punctuation and checks the 60-character limit.

## Rebuild

From the repository root, save the two pinned source files as work/clean-en.csv and work/rated-source.json. In PowerShell 7 run the following commands with Node.js installed.

~~~powershell
Import-Csv work/clean-en.csv | Select-Object full_joke,humour_label | ConvertTo-Json -Compress | Set-Content work/cc.json -Encoding utf8
node tools/rank-jokes.js work/rated-source.json work/cc.json
~~~
