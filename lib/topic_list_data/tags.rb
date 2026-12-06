# frozen_string_literal: true

module TopicListData
  module Tags
    def self.visible_tag_ids(guardian)
      db = TopicListData.db
      if guardian.is_admin?
        TagsQueries::AllTagIds.call(db).to_set
      else
        TagsQueries::VisibleTagIds.call(
          db,
          group_ids: permitted_group_ids(guardian),
          category_ids: guardian.allowed_category_ids,
        ).to_set
      end
    end

    def self.hidden_tag_names(guardian)
      TagsQueries::HiddenTagNames.call(TopicListData.db, group_ids: permitted_group_ids(guardian))
    end

    def self.top_tags(guardian, scope_category_ids:, limit:)
      db = TopicListData.db
      rows =
        if guardian.is_admin?
          TagsQueries::TopTags.call(db, scope_category_ids:, limit:)
        else
          TagsQueries::TopVisibleTags.call(
            db,
            scope_category_ids:,
            limit:,
            group_ids: permitted_group_ids(guardian),
            category_ids: guardian.allowed_category_ids,
          )
        end
      names = localized_names(rows)
      rows.map do |row|
        {
          id: row.id,
          name: names.fetch(row.id, row.name),
          slug: row.slug.presence || "#{row.id}-tag",
        }
      end
    end

    def self.permitted_group_ids(guardian)
      ids = [Group::AUTO_GROUPS[:everyone]]
      ids.concat(guardian.user.belonging_to_group_ids) if guardian.authenticated?
      ids
    end

    def self.localized_names(rows)
      return {} unless SiteSetting.content_localization_enabled

      ids =
        rows.filter_map do |row|
          row.id if row.locale.present? && !LocaleNormalizer.is_same?(row.locale, I18n.locale)
        end
      return {} if ids.empty?

      locale = I18n.locale.to_s.sub("-", "_")
      translations = TagsQueries::Localizations.call(TopicListData.db, tag_ids: ids)
      translations
        .transform_values do |localizations|
          match =
            localizations.find { |row| row.locale == locale } ||
              localizations.find { |row| LocaleNormalizer.is_same?(row.locale, locale) }
          if match.nil? && SiteSetting.content_localization_use_default_locale_when_unsupported
            fallback = SiteSetting.default_locale.to_s.sub("-", "_")
            match = localizations.find { |row| LocaleNormalizer.is_same?(row.locale, fallback) }
          end
          match&.name
        end
        .compact
    end
    private_class_method :permitted_group_ids, :localized_names
  end
end
