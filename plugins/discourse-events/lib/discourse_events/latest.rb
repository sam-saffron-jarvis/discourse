# frozen_string_literal: true

require_relative "latest_queries"

module DiscourseEvents
  module Latest
    FIELDS = {
      Events::TOPIC_POST_EVENT_STARTS_AT => :event_starts_at,
      Events::TOPIC_POST_EVENT_ENDS_AT => :event_ends_at,
      Events::TOPIC_POST_EVENT_ALL_DAY => :event_all_day,
    }.freeze

    def self.load(page)
      if !SiteSetting.discourse_events_enabled || !SiteSetting.discourse_post_event_enabled ||
           !SiteSetting.display_post_event_date_on_topic_title || page.ids.empty?
        return {}
      end

      by_topic = {}
      rows = LatestQueries::TopicFields.call(page.db, topic_ids: page.ids, names: FIELDS.keys)
      rows.each do |topic_id, name, value|
        fields = (by_topic[topic_id] ||= {})
        if fields.key?(name)
          fields[name] = [fields[name]] unless fields[name].is_a?(Array)
          fields[name] << value
        else
          fields[name] = value
        end
      end
      by_topic
    end

    def self.fields(_page, _topic, attachment)
      return {} if attachment.nil?

      FIELDS.each_with_object({}) do |(field_name, json_key), fields|
        next unless attachment.key?(field_name)

        value = attachment[field_name]
        if json_key == :event_all_day
          fields[json_key] = true if Events.topic_event_all_day(value)
        elsif (date = Events.parse_topic_event_date(value))
          fields[json_key] = date.as_json
        end
      end
    end
  end
end
