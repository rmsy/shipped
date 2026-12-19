# #412 status bar check

Build: `claude/project-thread-qxley4` at c21ed81, Debug, iPhone simulator
(Shipped-sim-1), status bar time overridden to 9:41.

| Shot | Launch | Appearance | Status bar type |
| --- | --- | --- | --- |
| a-today-goalMet-dark | `-scene today -fixture goalMet` | dark | dark on orange |
| b-today-threeOfFive-dark | `-scene today -fixture threeOfFive` | dark | light (system) |
| c-paywall-subscriptionEnded-dark | `-scene paywall -fixture subscriptionEnded` | dark | dark on orange |
| d0-app-recap-dark | `-fixture goalMet` (recap cover first) | dark | light |
| d1-app-today-goalMet-dark | same, after closing the recap | dark | dark on orange |
| d2-app-history-dark | same, History tab | dark | light |
| d3-app-you-dark | same, You tab | dark | light |
| d4-app-settings-subscription-stub-dark | You > Settings > Subscription (stub, #124) | dark | light |
| d5-tab-switch-statusbar-frames | video frames, Today > History > Today | dark | see below |
| e-onboarding-paywall-step-dark | `-scene onboarding -fixture subscriptionEnded`, step 12 | dark | dark on orange |
| f1-today-goalMet-light | `-scene today -fixture goalMet` | light | dark on orange |
| f2-paywall-subscriptionEnded-light | `-scene paywall -fixture subscriptionEnded` | light | dark on orange |
| f3-today-threeOfFive-light | `-scene today -fixture threeOfFive` | light | dark (system) |
| f4-light-statusbars-cropped | f1, f2, f3 status bars stacked | light | |

d5 is every recorded frame of the status bar, in order, left to right. Today
to History (top): after the tab crossfade the status bar stays dark-type on
History's black for about 0.5 s (4.39 s to 4.92 s in the recording), so the
time and Wi-Fi are invisible, then light type appears at once. History to
Today (lower): dark type arrives about 50 ms before the orange, which is hardly
visible.
