# frozen_string_literal: true

module DiscourseSolved
  module Latest
    Attachment = Struct.new(:answer_author_ids, :can_have_answer, keyword_init: true)

    def self.queue(page, pipeline)
      return if !SiteSetting.solved_enabled

      answers = pipeline.call(LatestQueries::AnswerAuthors, topic_ids: page.ids)
      if page.category_ids.present?
        fields =
          pipeline.call(
            LatestQueries::CategoryFields,
            category_ids: page.category_ids,
            empty_box: EMPTY_BOX_ON_UNSOLVED_CUSTOM_FIELD,
            enable_answers: ENABLE_ACCEPTED_ANSWERS_CUSTOM_FIELD,
          )
        tags = queue_solved_tags(page, pipeline)
      end
      [answers, fields, tags]
    end

    def self.load(page, queued)
      answers, fields, tags = queued
      by_topic = {}
      answers.value.each do |topic_id, user_id|
        authors = (by_topic[topic_id] ||= Attachment.new(answer_author_ids: [])).answer_author_ids
        authors << user_id if user_id
      end
      return by_topic if !fields

      category_fields =
        fields.value.to_h do |id, show_empty_box, enable_answers|
          [id, [show_empty_box, enable_answers]]
        end
      topics_with_empty_box =
        page.topics.select { |topic| category_fields[topic.category_id]&.first }
      tagged_topic_ids = tags&.value || []
      topics_with_empty_box.each do |topic|
        attachment = (by_topic[topic.id] ||= Attachment.new)
        attachment.can_have_answer =
          SiteSetting.allow_solved_on_all_topics ||
            (
              !topic.closed && !topic.archived &&
                (category_fields[topic.category_id].last || tagged_topic_ids.include?(topic.id))
            )
      end
      by_topic
    end

    def self.fields(_page, _topic, attachment)
      return {} if !SiteSetting.solved_enabled

      fields = { has_accepted_answer: !attachment&.answer_author_ids.nil? }
      fields[:can_have_answer] = attachment.can_have_answer unless attachment&.can_have_answer.nil?
      fields
    end

    def self.poster_user_ids(attachment)
      attachment&.answer_author_ids || []
    end

    def self.queue_solved_tags(page, pipeline)
      return if SiteSetting.allow_solved_on_all_topics || SiteSetting.enable_solved_tags.blank?

      ids = page.topics.filter_map { |topic| topic.id if !topic.closed && !topic.archived }
      return if ids.empty?

      pipeline.call(
        LatestQueries::TopicsWithSolvedTags,
        topic_ids: ids,
        names: SiteSetting.enable_solved_tags.split("|"),
      )
    end
    private_class_method :queue_solved_tags
  end
end
