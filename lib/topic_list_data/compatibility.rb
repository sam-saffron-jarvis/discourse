# frozen_string_literal: true

module TopicListData
  # The Rack selector checks this before leasing a native connection or doing auth.
  module Compatibility
    LEGACY_MODIFIERS = %i[topic_query_create_list_topics topic_query_apply_ordering_result].freeze
    OP_LIKES = :serialize_topic_op_likes_data
    THEME_CACHE_KEY = "native_latest:op_likes_theme"

    class << self
      attr_writer :ported_results_filter

      def supported?
        if SiteSetting.content_localization_enabled || SiteSetting.nested_replies_enabled
          return false
        end

        if (hooks = unsupported_hooks).any?
          hooks.each { |plugin, hook| warn_once(plugin, hook) }
          return false
        end

        # Legacy plugins can mutate the public Array directly. The voting port
        # covers exactly one known Proc; in O(1) we can detect any other entry,
        # including replacement in place. Don't enumerate it on the hot path.
        callbacks = TopicQuery.results_filter_callbacks
        known_callbacks =
          callbacks.empty? ||
            (callbacks.length == 1 && callbacks.first.equal?(@ported_results_filter))
        if !known_callbacks
          callback = callbacks.first.equal?(@ported_results_filter) ? callbacks[1] : callbacks.first
          warn_once(source_plugin(callback), :results_filter_callbacks)
          return false
        end

        case Theme.cache[THEME_CACHE_KEY]
        when false
          true
        when nil
          # A cache clear (including in another worker) must not sneak an AR
          # probe into a native request. Refill now and use AR for this request.
          prime_theme_cache!
          false
        else
          false
        end
      end

      def prime_theme_cache!
        # Theme selection can depend on the authenticated viewer and components.
        # Conservatively use AR site-wide if any installed theme opts in.
        Theme.cache[THEME_CACHE_KEY] = ThemeModifierSet.exists?(serialize_topic_op_likes_data: true)
      end

      def hooks_changed!
        @hooks_revision = Object.new
      end

      def modifier_changed!(name)
        hooks_changed! if name == OP_LIKES || LEGACY_MODIFIERS.include?(name)
      end

      private

      def unsupported_hooks
        revision = @hooks_revision
        cached = @cached_hooks
        return cached.last if cached && cached.first.equal?(revision)

        candidates = []
        # Do not invoke OP-like modifier blocks in preflight, even if their
        # result might be false. Only the legacy query hooks have native ports.
        (LEGACY_MODIFIERS + [OP_LIKES]).each do |hook|
          DiscoursePluginRegistry.each_modifier_registration(hook) do |plugin, block|
            candidates << [plugin, hook, block]
          end
        end
        DiscoursePluginRegistry._raw_topic_preloader_associations.each do |registration|
          candidates << [registration[:plugin], :topic_preloader_associations, nil]
        end
        TopicList.each_preload_registration do |hook, plugin, block|
          candidates << [plugin, hook, block]
        end
        ports = TopicListData.extensions.values
        hooks =
          candidates
            .filter_map do |plugin, hook, block|
              if plugin && hook != OP_LIKES &&
                   ports.any? { |port|
                     port.plugin.equal?(plugin) && port.ported_hooks.include?(hook)
                   }
                next
              end

              name = plugin.name.presence if plugin.respond_to?(:name)
              [name || source_plugin(block), hook]
            end
            .uniq
            .freeze
        @cached_hooks = [revision, hooks].freeze
        hooks
      end

      def source_plugin(callback)
        path, line = callback.source_location if callback.respond_to?(:source_location)
        path&.[](%r{(?:\A|/)plugins/([^/]+)/}, 1) || (path && "#{path}:#{line}") || "unknown plugin"
      end

      def warn_once(plugin, hook)
        @logged_hooks ||= Set.new
        if @logged_hooks.add?([plugin, hook])
          Rails.logger.warn("Native Latest falling back to Active Record: #{plugin} (#{hook})")
        end
      end
    end
  end
end
