class JourneyDataStore
  class KeyNotFound < StandardError; end

  # Standalone mode: session-backed (existing behaviour)
  class SessionStore
    def initialize(session, resource_id)
      @session = session
      @resource_id = resource_id
    end

    def read
      @session[@resource_id] || raise(KeyNotFound)
    end

    def write(data)
      @session[@resource_id] = data
    end

    def init(data = {})
      @session[@resource_id] ||= data
    end

    def delete
      @session.delete(@resource_id)
    end
  end

  # Embedded mode: Redis-backed via Rails.cache
  class RedisStore
    CACHE_KEY_PREFIX = "embedded-journey-data".freeze

    def initialize(resource_id, session_id)
      @resource_id = resource_id
      @session_id = session_id
    end

    def read
      Rails.cache.read(cache_key) || raise(KeyNotFound)
    end

    def write(data)
      Rails.cache.write(cache_key, data, expires_in: 12.hours)
    end

    def init(data = {})
      write(data) unless Rails.cache.exist?(cache_key)
    end

    def delete
      deleted = delete_answers
      delete_header_username
      deleted
    end

    def read_header_username
      value = Rails.cache.read(header_username_cache_key)
      value if value.is_a?(String) && value.present?
    end

    def write_header_username(value)
      if value.is_a?(String) && value.present?
        Rails.cache.write(header_username_cache_key, value, expires_in: 12.hours)
      else
        delete_header_username
      end
    end

  private

    def delete_answers
      Rails.cache.delete(cache_key)
    end

    def delete_header_username
      Rails.cache.delete(header_username_cache_key)
    end

    def header_username_cache_key
      "#{cache_key}:header-username"
    end

    def cache_key
      raise KeyNotFound if @session_id.blank?

      session_digest = Digest::SHA256.hexdigest([@resource_id, @session_id].join("\0"))
      "#{CACHE_KEY_PREFIX}:#{session_digest}"
    end
  end
end
