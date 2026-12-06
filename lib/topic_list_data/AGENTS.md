# Native Latest

The benchmark Rack selector checks compatibility before auth. `ListController` →
`Page.load` → named queries and plugin loaders → `Renderer.dump`. Unknown legacy
list/query/preload hooks fall back to AR. Only declare `ported_hooks` for legacy
hooks the native extension actually replaces; pass the owning plugin instance.

`Latest.variant(*parts)` selects the statement on each request. Unseen variants
compile on first use; `rake qsql:check:json` checks every valid combination.
Declare standalone queries in `lib/topic_list_data/*_queries.rb` or a plugin's
`lib/**/{latest_queries,topic_list_queries}.rb`. They must load without Rails.

## Add a field

Register the extension with `TopicListData.register` in the plugin's initialization.
Extension names and field ownership must be unique. Only return declared keys.
Add the field to the legacy serializer as well so both paths agree, including order.

- `queue(page, pipeline)` optionally queues reads based on `page.ids`,
  `page.category_ids`, page topics, and viewer permissions. Return a result
  handle (or related handles/context), or `nil` to disable the extension for
  this request. Do not read handles inside `queue`; do not perform writes.
- `load(page, queued)` consumes the queued handles via `.value` after the
  shared batch drains. Return attachments keyed by topic ID. Queries that
  need the first batch's results can run here; batch them if independent.
- `fields(page, topic, attachment)` returns the fields to serialize; a field
  omitted from the hash is not the same as `nil`. No database reads here.
  A fields-only extension can omit `queue` and `load`; its attachment is `nil`.
- `poster_user_ids(attachment)` optionally contributes IDs for poster hydration.

For example, a title-length field can declare `TitleLengths = many(<<~SQL).index_by(:id).skip_if_empty(:ids)`
with `SELECT id, char_length(title) AS title_length FROM topics WHERE id = ANY(:ids)`.
Queue it with `pipeline.call(LatestQueries::TitleLengths, ids: page.ids)` and return
`queued.value` from `load`. In `fields`, emit the length from the topic's attachment.
