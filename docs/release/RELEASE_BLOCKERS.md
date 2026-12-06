# Release blockers vs cosmetic items

Status as of `main` `a444e32` plus open PR #51. Nothing is verified on real devices or staging.

## Blockers (must be closed or explicitly accepted by the owner)
| # | Blocker | Owner | Evidence / note |
|---|---|---|---|
| B1 | Expired access token breaks tickets, loyalty, visits, requests (misleading "session expired") | engineering | fix in PR #51, merge needs review |
| B2 | In-app account deletion (Apple 5.1.1(v), Google Play) | product + Legal + engineering | implemented in PR #53, unmerged; owner permission and Legal/DevOps gates open |
| B3 | Privacy policy URL and approved consent version missing; release build throws at launch without them | Legal | CONTRACT_AUDIT C2 |
| B11 | Public lead endpoints were unthrottled; birthday requests reach only the FastAPI inbox, no manager is notified | engineering + Jarvis/Codex | rate limit added (PR `claude/mobile-rc-fixes`); routing: `BIRTHDAY_REQUEST_TO_CRM.md` |
| B4 | Real Google and Apple sign-in on devices and session restore not verified | QA | needs owner accounts |
| B5 | iOS Google sign-in needs `GOOGLE_IOS_REVERSED_CLIENT_ID`; Apple team and signing missing | owner | project settings empty |
| B6 | Staging backend not confirmed; compatibility with the deployed backend unverified | ops | no VPS access used |
| B7 | Production server env not read: `ONLINE_PAYMENTS_ENABLED=false`, no mock/dev flags | ops | UNVERIFIED |
| B8 | Production data for each centre; StarKids details and brand decision | owner | V1 doc |
| B9 | If the app is used for entry: staff redemption not tested | QA | admin scanner only |
| B10 | Store assets: accounts, keystore, APNs key, listings, review accounts | owner | STORE_READINESS |

## Should fix before public release (not blocking internal testing)
App-level privacy manifest check; remove `NSAllowsLocalNetworking`; confirm image rights (`IMAGE_PROMPTS.md` already moved to `docs/redesign/`); staging builds use the production Firebase project; Kazakh native review; F3 to F6 from the PR #48 review.

## Cosmetic
`0 ₸` price shown as is; inert `starkids://payments` Android intent filter; generic 403/404/422/500 messages; standalone prices page.
