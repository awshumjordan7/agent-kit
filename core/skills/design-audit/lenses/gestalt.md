# Lens: visual grouping (Gestalt)

Ask, per screen
- **Proximity** — are related controls close together and unrelated ones separated? Does spacing tell the truth about relationships? (needs browser evidence)
- **Similarity** — do things that behave the same look the same (buttons, links, chips)? Do things that behave differently look different?
- **Target size and placement** — the time to hit a target grows with its distance and shrinks with its size (Fitts's Law, lawsofux.com). Is the main action large enough and near where the user's attention already is? Are small targets crowded so a miss lands on a neighbour? Is a destructive action never larger or more prominent than the main action, and set apart from it? Use the rendered sizes the capture recorded; without them, judge from the screenshot and say so. (needs browser evidence)
- **Continuity / alignment** — do columns, labels, and inputs line up so the eye can scan? (needs browser evidence)
- **Common region** — do cards/panels contain exactly one concept?
- **Hierarchy and choices** — can you tell in two seconds what the page is for and what to do first? Is the main action or content visually dominant, or is it competing with chrome? At the main decision point, count the competing choices of equal weight: each extra choice slows the decision (Hick's Law, lawsofux.com), so flag options that could be grouped, defaulted, or removed. (needs browser evidence for dominance; the choice count can come from code)

Severity: MEDIUM when grouping misleads (a control appears to belong to the wrong thing), a destructive action outweighs or crowds the main one, or the main decision point offers too many equal choices; LOW for alignment and rhythm.
