# Offshore Budgeting localization audit

The baseline is commit `8220e1e6` on `main`, before the Russian localization work. The project declares English as its source language and supports Arabic, German, Spanish, French, Brazilian Portuguese, and Simplified Chinese.

## Baseline coverage

| Resource | Entries | English | Arabic | German | Spanish | French | Brazilian Portuguese | Simplified Chinese |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| App strings | 2,739 | 2,739 | 2,739 | 2,739 | 2,739 | 2,739 | 2,739 | 2,739 |
| Widget strings | 151 | 151 | 151 | 151 | 151 | 151 | 151 | 151 |
| iOS App Shortcuts | 16 | 16 | 16 | 16 | 16 | 16 | 16 | 16 |
| Mac Catalyst App Shortcuts, active phrases | 10 | 10 | 10 | 10 | 10 | 10 | 10 | 10 |
| App InfoPlist | 5 | 5 | 5 | 5 | 5 | 5 | 5 | 5 |
| Widget InfoPlist | 1 | 1 | 1 | 1 | 1 | 1 | 1 | 1 |
| Settings.bundle Root | 69 | 69 | 69 | 69 | 69 | 69 | 69 | 69 |
| Settings.bundle Notifications labels | 9 | 9 | 9 | 9 | 9 | 9 | 9 | 9 |

The app and widget catalogs also have four and one entries marked as non-translatable, respectively. English coverage includes the English key when the catalog has no separate English value. There are 807 explicit English localizations in the app catalog and 32 in the widget catalog. English InfoPlist values come from build settings. The Settings.bundle notification panes also use 24 hour and 60 minute choices. Arabic supplies localized values for all 84 choices. English uses the original labels, and the other five languages supply hour labels and use the original minute labels.

## Findings before changes

- The default audit passes for all six translations and the 17 audit-script tests pass. The script checks translation state, format arguments, plural fallback and selected source call sites. Its default catalog list omits Mac Catalyst, its source coverage covers selected paths, and it does not check Settings.bundle.
- The Mac Catalyst shortcut catalog has one extra English-only phrase set for “Start excursion mode.” Its six phrases are available on iOS. The Catalyst provider has no corresponding shortcut. Auditing that file explicitly reports the same missing entry for all six languages. The ten active Catalyst phrases match their source and have translations.
- The four catalogs have no duplicate JSON member names. The app has 106 repeated English display values across 233 keys. These include a mix of semantic keys and literal or feature-specific keys such as “Accounts,” “Actual Income,” and “None.” They require caller and context review before consolidation. Widget display values have no verbatim duplicates.
- Xcode marked 365 app entries and 10 widget entries stale. The Mac Catalyst and iOS compiler passes still extract 23 of those app keys. Mac Catalyst extracted 2,308 distinct app keys and 107 widget keys. iOS extracted 2,324 distinct app keys and 110 widget keys. The same seven app omissions belong to development previews. All widget keys extracted by either compiler pass were present. The packaged French app includes all 365 stale keys. Dynamic helpers therefore require source review before removing entries.
- The app has three existing keys with plural variations. All six target languages have an `other` form for these entries. Other count strings are currently flat, including “Apply %lld limits.” and budget batch confirmations. Russian needs plural variants where a number changes the surrounding words, or wording with an invariant label.
- Context comments are absent for 1,825 app keys and 66 widget keys. Of these, 83 and 13 respectively contain a percent sign in the key. This includes punctuation and simple counts, as well as genuine translator-context gaps. Prioritize ambiguous labels and strings with multiple arguments or different grammatical uses.
- Source review confirmed untranslated runtime strings in calendar quick ranges, expense reconciliation summaries and validation, card detail empty states, local authentication feedback, income keyboard actions, savings ledger labels, reconciliation search, What If screens, and preset recurrence guidance. Expense entry guidance and the CSV row editor already use localizable types. The app honors its explicit currency preference. Production widgets use the system region’s currency. Unifying those policies would change how existing widget amounts are labeled.

## Fixes from the audit

- Removed two superseded Help entries that claimed deleting a card also deletes linked income. Current Help, delete confirmations, and the deletion service agree that income stays in the workspace with its card assignment cleared.
- Extended the default audit to cover both Shortcuts catalogs, check Settings.bundle against its source panes, check InfoPlist keys for project locales, and require all four Russian plural forms when a Russian plural is defined.
- Routed confirmed runtime labels through the app catalog and added translator context for new strings. The new preset recurrence strings preserve integer arguments so the catalog can choose the right plural.
- Kept the other stale and repeated entries where caller or usage evidence varies. For example, duplicate display values can represent separate navigation and recurrence contexts. The catalog now distinguishes the two short App Shortcuts tile titles from their full labels.

## Russian coverage and verification

| Surface | Russian coverage |
| --- | ---: |
| App strings | 2,814 of 2,814 |
| Widget strings | 151 of 151 |
| App Shortcuts phrases | 16 of 16 on iOS and 10 of 10 on Mac Catalyst |
| App and widget InfoPlist | 6 app keys and 1 widget key |
| System Settings | 69 Root keys, 9 notification labels, and 24 localized hour choices |

The four catalog audits passed across all seven target languages, as did the 18 audit-script tests. All 658 app unit tests passed on the existing iPhone simulator. The app and extension builds produced Russian bundles for iOS, iPhone simulator, and Mac Catalyst. A final comparison with compiler extraction found catalog coverage for all app production keys on iOS and Mac Catalyst and all extracted widget keys. The seven app keys outside the catalog are development preview copy. The built app contains 13 Russian plural entries. Foundation verified budget counts at 0, 1, 2, 5, 11, 21, 22, and 25, and used the second format argument to pluralize a recurring expense. Russian date and number formatting preserved an explicit USD selection in Offshore.

The existing iPhone 18 Pro simulator on iOS 27.2 displayed Russian Home, Review Today, Savings Period Review, and a small Income widget. The production widget used the simulator’s United States regional formats. Shortcuts listed all six iOS actions in Russian, and running Review Today returned a Russian summary. The two shortened Russian titles fit on the iPhone Shortcuts tiles. A signed simulator build enabled WidgetKit and Shortcuts discovery on this device. Launching Offshore with unsupported Italian ahead of English displayed English as expected.

iOS widget sizes beyond the small Income widget, hardware Siri invocation, and interactive Mac Catalyst layouts remain outside the simulator smoke test. English content in third-party shortcut downloads and historical Help screenshots is a separate asset localization decision. The app’s in-bundle Help text and shortcut setup captions are covered by the catalog.

## App Store Connect handoff

Add Russian to the editable release and App Information. Prepare the Russian subtitle, description, keywords, release notes, and any localized screenshots for that release. Check the localized support and privacy URLs and preview both the product page and the installed app in Russian. [Apple’s setup instructions](https://developer.apple.com/help/app-store-connect/manage-app-information/localize-app-information) and [supported storefront languages](https://developer.apple.com/help/app-store-connect/reference/app-information/app-store-localizations) cover the metadata setup.
