# Product

<!-- impeccable:product-schema 1 -->

## Platform

ios

## Stack

Primary iPhone client: SwiftUI + RealityKit, migrated at the user’s request on 7 October 2026. Android/Expo has been removed from the active repository at the user’s request. Cloudflare serves the native client; other platforms are deferred.

## Users

People preparing to learn road rules and practice theory-test questions for a country whose language is not their native language. The first mobile mockups use Germany with explanations in Russian.

## Product Purpose

Teach country-specific road rules through short interactive lessons, practice tests, and explanations that help the learner understand mistakes. The user's intended product includes both theory and test preparation.

## Positioning

Learn another country's driving rules in a familiar language through playful, interactive road situations. The user proposed drawing driving directions or trajectories as an exercise.

## Operating Context

Short sessions on a phone, followed by practice tests and review of mistakes. Users may use phone haptics and motion sensors in selected exercises.

## Capabilities and Constraints

- Native iPhone development is the current scope; Android, desktop and web are deferred.
- The desired experience has stronger gamification, inspired by Duolingo's short lesson rhythm.
- The current client supports DE/BY/KZ/PL/GB/RU/UZ and ru/de/pl/en/kk/uz/be. Study language and rule country are independent. Content verification status must remain explicit.
- First lesson example: German rules, Russian explanations. The working product name is RoadWit. Category B is confirmed for Germany, Kazakhstan, Poland and Great Britain, with Russian translations and source originals. Only openly reusable question banks are authorized for now; paid licensing is deferred (2026-10-07).
- The user requested email/password registration, sign-in and Face ID..
- A guest can try the first lesson before creating an account (confirmed 2026-10-06).
- Test account services run on permanent Cloudflare HTTPS hosting (Workers, internal Durable Objects and a separate D1 database). Email recovery delivery and public-release readiness remain open.
- Native author-course drafts now cover core category B topic groups in Germany, Belarus, Kazakhstan, Poland, Great Britain, Russia and Uzbekistan. Concrete gaps remain in country coverage matrices; no full official-exam completeness or expert approval is claimed. Content is bundled and editorially versioned, distinct from source-snapshot API refresh.
- Motion-based interactions must have touch alternatives so learning does not depend on a sensor or permission.

## Evidence on Hand

The current repository contains approved cinematic splash/auth artwork, seven-country decorative scenes, source-bound traffic illustrations and authored course drafts. Open official Polish text questions are separate from RoadWit. author content. Translation packages are structurally complete but not expert-reviewed; official-exam completeness and independent curriculum validation are not established. See docs/UX_GUIDELINES.md and the dated UX audit for implementation guidance and evidence limits.

## Product Principles

- Show a road situation before testing recall of a rule.
- Explain mistakes in the learner's study language and connect them to the local rule.
- Make progress visible without sacrificing accuracy.
- Keep road-rule content versioned by jurisdiction and source.

## UX текущей тестовой версии — 2026-10-08

Приложение ведёт от одного следующего шага в курсе к короткой теории/практике/назначенному повторению; альтернативы сгруппированы в тренировке. Черновики разных уроков сосуществуют; экзамен сохраняется отдельно, таймер продолжает идти. Гость выбирает страну и язык, результат остаётся локальным; автоматический перенос в аккаунт не обещается. Записи автошколы и календарь имеют отдельную ручную облачную копию. Тестовые функции бесплатны, почтовая доставка и продажи выключены. Текущая реализация/редакторские остатки: [IMPLEMENTATION.md](docs/ux/audit-2026-10-08/IMPLEMENTATION.md).
# Авторское понимание — 2026-10-09

Курс понимания отделён от экзаменационной практики: пример → действие и причина → изменённая ситуация → повтор минимум через сутки после последнего ответа темы. Ошибки возвращаются раньше. Текущий объём — 48 концепций / 192 случая семи стран, ru + шесть переводов. Показатель новых случаев относится только к первой завершённой попытке, не к первому просмотру и не к готовности к экзамену. Журнал и черновики этого курса пока только локальные на iPhone. Независимая преподавательская/языковая приёмка и сравнительный пилот ещё не проведены; см. docs/learning-quality-pilot.md.
