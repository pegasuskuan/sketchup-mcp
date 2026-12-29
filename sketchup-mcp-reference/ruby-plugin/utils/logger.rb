# frozen_string_literal: true

module SU_MCP
  module Utils
    class Logger
      LEVELS = { debug: 0, info: 1, warn: 2, error: 3 }.freeze

      def initialize(prefix = "MCP", level = Config::LOG_LEVEL)
        @prefix = prefix
        @level = LEVELS[level] || LEVELS[:info]
        @console_available = defined?(SKETCHUP_CONSOLE)
        @formatter = method(:format_message)
      end

      def debug(msg, context = nil)
        log(:debug, msg, context)
      end

      def info(msg, context = nil)
        log(:info, msg, context)
      end

      def warn(msg, context = nil)
        log(:warn, msg, context)
      end

      def error(msg, context = nil)
        log(:error, msg, context)
      end

      # 設定自定義格式化器
      def set_formatter(&block)
        @formatter = block
      end

      # 取得目前等級
      def level
        LEVELS.key(@level)
      end

      # 設定等級
      def level=(new_level)
        @level = LEVELS[new_level] || LEVELS[:info]
      end

      private

      def log(level, msg, context = nil)
        return unless LEVELS[level] >= @level

        formatted = @formatter.call(level, msg, context)

        if @console_available
          begin
            SKETCHUP_CONSOLE.write(formatted + "\n")
          rescue
            puts formatted
          end
        else
          puts formatted
        end
        STDOUT.flush
      end

      def format_message(level, msg, context)
        timestamp = Time.now.strftime("%H:%M:%S.%L")
        base = "[#{timestamp}] #{@prefix} [#{level.upcase}]: #{msg}"

        if context
          context_str = context.is_a?(String) ? context : context.inspect
          "#{base} | #{context_str}"
        else
          base
        end
      end
    end

    # 結構化日誌記錄器 - 適用於 JSON 輸出
    class StructuredLogger
      LEVELS = { debug: 0, info: 1, warn: 2, error: 3 }.freeze

      def initialize(prefix = "MCP", level = Config::LOG_LEVEL, output = $stdout)
        @prefix = prefix
        @level = LEVELS[level] || LEVELS[:info]
        @output = output
      end

      def debug(msg, **context)
        log(:debug, msg, context)
      end

      def info(msg, **context)
        log(:info, msg, context)
      end

      def warn(msg, **context)
        log(:warn, msg, context)
      end

      def error(msg, **context)
        log(:error, msg, context)
      end

      private

      def log(level, msg, context)
        return unless LEVELS[level] >= @level

        entry = {
          timestamp: Time.now.iso8601(3),
          level: level.to_s,
          logger: @prefix,
          message: msg,
          context: context.empty? ? nil : context
        }.compact

        @output.puts(entry.to_json)
        @output.flush
      end
    end
  end
end