# Native Latest

The benchmark Rack selector checks compatibility **before auth**. `ListController` →
`Page.load` → named queries and plugin loaders → `Renderer.dump`. Unknown legacy
list/query/preload hooks fall back to AR. Only declare `ported_hooks` for legacy
hooks the native extension actually replaces; pass the owning plugin instance.

`Latest.variant(*parts)` selects the statement on each request. Unseen variants
compile on first use; `qsql check` covers every valid combination independently.

## Add a field: Post Voting title length

The example emits `verify3_vote_topic_title_length` **only** on post-voting topics.
All four files live in `plugins/discourse-post-voting/`:

1. `lib/post_voting/latest_queries.rb`: standalone `PostVoting::LatestQueries`
   (no Rails dependencies). Inside `if defined?(Qsql)`, `extend Qsql::Queries` and
   declare `TitleLengths = many("SELECT id, char_length(title) AS title_length FROM topics WHERE id = ANY(:ids)")`.
   The guard lets ordinary Rails eager loading work without qsql. The checker
   finds **tracked** `*_queries.rb` files containing `extend Qsql::Queries`; stage
   a new file before running it.
2. `lib/post_voting/latest.rb`: `require_relative "latest_queries"` so boot loads
   the query before qsql compiles it. `load(page)` calls
   `LatestQueries::TitleLengths.call(page.db, ids: page.ids).index_by(&:id)`, or
   returns `nil` if disabled. In the existing post-voting branch of
   `fields(page, topic, attachment)`, return
   `{ is_post_voting: true, verify3_vote_topic_title_length: attachment.title_length }`;
   return `{}` in the other branch. Omission is not `nil`. Don't access AR here.
3. `plugin.rb`: inside the existing `if defined?(Qsql)`, require `latest` and
   add `verify3_vote_topic_title_length` to `TopicListData.register(:post_voting, …, fields: …)`.
   Extension names and field ownership must be unique. Only declared keys may be returned.
4. `extensions/topic_list_item_serializer_extension.rb`: also declare the legacy
   attribute **after** `:is_post_voting` (`base.attributes :is_post_voting, :verify3_vote_topic_title_length`).
   Return `object.title.length`; `include_verify3_vote_topic_title_length?` returns
   `object.is_post_voting?`. The native renderer uses the legacy declaration order,
   not the order in the loader's hash. Keep the include conditions identical.

The full worked diff is `verify3/scratch.patch` in the benchmark checkout.
From there run `bash phase3/check.sh`, `bash phase3/run.sh parity`, and
`bash phase3/run.sh zero-sql`. Check both the field value and omission in the captured JSON.
