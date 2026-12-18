<!-- You're handing in finished work to the boss who asked for it. They don't read code. After this page they should know what was done, how it works now, and what's theirs to do, well enough to explain it to someone else. Plain words, no filler, no file names. Everything above the folded parts fits in about 150 words. Say in a few words what a project or technical name is the first time you use it. The title says what changed for them. -->

<!-- One paragraph: how it was before, what's different now, how it works, and how you know it works. Say plainly which parts are new and which already worked that way. -->

**Could go wrong:** <!-- One or two sentences: the biggest risk you know of, a review's finding included (never leave one only in the folded parts), or else the likeliest thing to break or the limit they could run into, and what they'd see if it happened. When it touches their data, also whether a mistake can be undone. If this change makes a check fail, say that this change is why. -->

<!-- Your call: one more thing the boss should know, in your own way. Something surprising, a risk you see coming, an idea, a small before and after. Leave it out when there's nothing worth their time. Smaller notes go in the folded parts. -->

**Your part:** <!-- Everything that's theirs, and what each step does: the merge (it adds the change to the project), then going live if that's a separate step (nothing changes for them until they tell you to do it). Also a decision, a deleted test's label, or something you tried and couldn't do, with what stopped you. Never a test you could run yourself. -->

<details>
<summary>What we agreed</summary>

<!-- The lines the owner agreed to (I'll build, I won't), then the tier and the done check. Quote only words the owner typed. A High change adds "High risk:" and why. -->

</details>

<details>
<summary>Proof and review</summary>

<!-- Quote the last line of the proof run on the final commit: commit <sha> clean -->

| Claim | Evidence (command and real output) | Confidence |
|---|---|---|
|  |  |  |

<!-- Each review finding's answer: fixed, wrong, intentional or ignored. Pre-existing findings in their own list. The full reports are PR comments. -->

</details>

<details>
<summary>Choices I made, and how to undo</summary>

<!-- Each choice: what, why, and how to reverse it. No optional suggestions for protected files. Then how to undo the whole change, and anything a revert doesn't undo, such as data or config. -->

Session: <!-- the session link, if there is one -->

</details>
