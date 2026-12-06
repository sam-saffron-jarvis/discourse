# frozen_string_literal: true

module TopicListData
  class Renderer
    class Images
      def initialize(page, theme_modifiers)
        @page = page
        @theme_modifiers = theme_modifiers
        @share_size = Topic.share_thumbnail_size
      end

      def include_thumbnails?
        extra_sizes.present? || DiscoursePluginRegistry.topic_thumbnail_sizes.present?
      end

      def image_url(topic)
        upload = @page.uploads[topic.image_upload_id]
        records = @page.thumbnails_by_upload.fetch(topic.image_upload_id, [])
        thumbnail =
          records.find do |record|
            record.max_width == @share_size[0] && record.max_height == @share_size[1]
          end
        enqueue(topic.id, []) if thumbnail.nil? && thumbnailable?(upload)

        optimized = @page.optimized_images[thumbnail.optimized_image_id] if thumbnail
        raw_url = optimized&.url || upload&.url
        UrlHelper.cook_url(raw_url, secure: upload&.secure, local: true) if raw_url
      end

      def thumbnails(topic)
        upload = @page.uploads[topic.image_upload_id]
        return unless thumbnailable?(upload)

        infos = [thumbnail_info(nil, nil, upload, upload.secure)]
        sizes = (@thumbnail_sizes ||= Topic.thumbnail_sizes + extra_sizes)
        found = 0
        @page
          .thumbnails_by_upload
          .fetch(upload.id, [])
          .each do |thumbnail|
            next unless sizes.include?([thumbnail.max_width, thumbnail.max_height])
            found += 1
            if (image = @page.optimized_images[thumbnail.optimized_image_id])
              infos << thumbnail_info(
                thumbnail.max_width,
                thumbnail.max_height,
                image,
                upload.secure,
              )
            end
          end
        enqueue(topic.id, extra_sizes, include_extra_sizes: true) if found < sizes.length
        infos.sort_by! { |info| -info[:width] * info[:height] }
      end

      private

      def thumbnail_info(max_width, max_height, image, secure)
        {
          max_width:,
          max_height:,
          width: image.width,
          height: image.height,
          url: UrlHelper.cook_url(image.url, secure:, local: true),
        }
      end

      def thumbnailable?(upload)
        upload && upload.filesize < SiteSetting.max_image_size_kb.to_i.kilobytes && upload.width &&
          upload.height
      end

      def extra_sizes
        @extra_sizes ||= @theme_modifiers.topic_thumbnail_sizes
      end

      def enqueue(topic_id, sizes, include_extra_sizes: false)
        return unless SiteSetting.create_thumbnails
        key = "generate_topic_thumbnail_enqueue_#{topic_id}_#{sizes.inspect}"
        return unless Discourse.redis.set(key, 1, nx: true, ex: 1.minute)
        args = { topic_id: }
        args[:extra_sizes] = sizes if include_extra_sizes
        Jobs.enqueue(:generate_topic_thumbnails, args)
      end
    end
  end
end
