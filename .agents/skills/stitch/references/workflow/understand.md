# Understand: Analysis and Synthesis

Synthesize workspace findings and uncover cross-loop patterns using the pre-materialized markdown wiki.

## The wiki

Run `stitch wiki generate` to materialize the full workspace graph (loops, insights, and solutions) into searchable markdown files under `.stitch/wiki`:
- **Full workspace view**: inspect all loops, insights, and solutions together instead of paginating individual API responses.
- **Cross-loop comparison**: search across files to compare findings and spot structural relationships or distribution gaps across the full dataset.

## Wiki analysis patterns

Run these searches from `.stitch/wiki`:
- **Map insights to loops**: `grep 'insights/' priorities/*.md`
- **Check priority distribution across insights**: `grep -h 'P[0-4]' insights/*.md | sort | uniq -c`
- **Count solutions per insight**: `for f in insights/*.md; do echo "$(grep -c 'solutions/' "$f") $(basename $f)"; done | sort -rn`

## Cross-loop synthesis

Stitch analyzes each loop independently and does not automatically link shared root causes across loops (for example, a CI/CD loop finding `"caching disabled"` and a dead-code loop finding `"unused dependencies slow installs"` may both point to the same build system). When you find cross-cutting patterns that describe the same underlying problem from different angles, either create a spanning loop to surface deeper insights or record a manual synthesis document.
