# frozen_string_literal: true

RSpec.describe TopicListData::Page do
  fab!(:user)
  fab!(:topic, :topic_with_op)

  it "loads pipelined extension attachments before rendering the fields" do
    loader =
      Module.new do
        def self.queue(page, pipeline)
          pipeline.call(TopicListData::TopicsQueries::FirstPosts, ids: page.ids)
        end

        def self.load(_page, posts)
          posts.value
        end

        def self.fields(_page, _topic, post)
          post ? { fixture_first_post_id: post.id } : {}
        end
      end
    allow(TopicListData).to receive(:extensions).and_return({})
    TopicListData.register(:fixture_posts, loader:, fields: [:fixture_first_post_id])

    page =
      Qsql.with do |db|
        TopicListData.with_db(db) do
          viewer = TopicListData::Auth.find_viewer(user.id)
          described_class.load(
            viewer:,
            guardian: viewer.guardian,
            options: {
            },
            more_topics_url: nil,
          )
        end
      end

    result = page.topics.find { |entry| entry.id == topic.id }
    expect(page.plugin_fields(result)).to eq(fixture_first_post_id: topic.first_post.id)
  end
end
