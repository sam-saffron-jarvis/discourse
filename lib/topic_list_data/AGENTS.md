# Native Latest

`ListController` → `Page.load` → `Topics` + page projections + registered plugin loaders → `Renderer.dump`. Queries live in `*_queries.rb`, independent of Rails boot. `TopicsQueries::VARIANTS` lists all SQL shapes; `Topics.statement_and_binds` selects one and supplies its values. No SQL is assembled in requests. Use native loaders in place of relation-based `TopicQuery` or `TopicList` preload hooks; the alternate path cannot execute those hooks. Keep AR and native permission decisions together at the Guardian seam.

Add a plugin field in three places:

1. Define a named query in the plugin's `*_queries.rb`, e.g. `Answered = column("SELECT topic_id FROM discourse_solved_solved_topics WHERE topic_id = ANY(:ids)")`.
2. Register `TopicListData.register(:solved, loader: Latest, fields: [:has_accepted_answer])` from the plugin. `Latest.load(page)` calls `Answered.call(page.db, ids: page.ids)` and returns a map like `{ topic_id => true }`. Return `nil` to disable the extension for the whole page.
3. `Latest.fields(page, topic, attachment)` returns `{ has_accepted_answer: !!attachment }`. Return an empty hash for a field the AR serializer omits. Preserve the legacy attribute position; do not add an Active Record lookup or build model instances.

From the benchmark workspace, run `bash phase3/check.sh`, then `bash phase3/run.sh parity` and `bash phase3/run.sh zero-sql`. Keep byte ordering, omitted vs null fields, and permissions unchanged.
