# frozen_string_literal: true

module SU_MCP
  module Server
    class Connection
      attr_reader :socket, :buffer, :last_activity, :created_at

      def initialize(socket)
        @socket = socket
        @buffer = ""
        @last_activity = Time.now
        @created_at = Time.now
        @closed = false
      end

      def read_nonblock(size = Config::BUFFER_SIZE)
        return nil if @closed

        data = @socket.read_nonblock(size)
        @last_activity = Time.now
        data
      rescue IO::WaitReadable, Errno::EAGAIN
        nil
      rescue IOError, Errno::ECONNRESET, Errno::EPIPE => e
        close
        raise e
      end

      def write(data)
        return false if @closed

        @socket.write(data)
        @socket.flush
        @last_activity = Time.now
        true
      rescue IOError, Errno::EPIPE, Errno::ECONNRESET => e
        close
        raise e
      end

      def close
        return if @closed
        @socket.close rescue nil
        @closed = true
      end

      def closed?
        @closed || @socket.closed?
      end

      def timed_out?(timeout = Config::CLIENT_TIMEOUT)
        Time.now - @last_activity > timeout
      end

      def append_buffer(data)
        @buffer += data
      end

      def extract_lines
        lines = []
        while (idx = @buffer.index("\n"))
          line = @buffer[0..idx].strip
          @buffer = @buffer[idx + 1..-1] || ""
          lines << line unless line.empty?
        end
        lines
      end

      def peer_info
        @socket.peeraddr[2]
      rescue
        "unknown"
      end
    end

    class ConnectionManager
      def initialize(max_clients = Config::MAX_CLIENTS)
        @clients = []
        @max_clients = max_clients
        @logger = Utils::Logger.new("MCP::ConnectionManager")
      end

      def add(socket)
        if @clients.size >= @max_clients
          @logger.warn("Max clients reached, rejecting new connection")
          socket.close
          return nil
        end

        conn = Connection.new(socket)
        @clients << conn
        @logger.info("Client connected: #{conn.peer_info} (#{@clients.size}/#{@max_clients})")
        conn
      end

      def remove(conn)
        @clients.delete(conn)
        conn.close
        @logger.info("Client disconnected (#{@clients.size}/#{@max_clients})")
      end

      def each(&block)
        @clients.each(&block)
      end

      def cleanup_timed_out
        timed_out = @clients.select(&:timed_out?)
        timed_out.each { |conn| remove(conn) }
        timed_out.size
      end

      def size
        @clients.size
      end

      def empty?
        @clients.empty?
      end

      def compact!
        @clients.reject!(&:closed?)
      end

      def close_all
        (@clients || []).each do |conn|
          begin
            conn.close
          rescue StandardError
            nil
          end
        end
        @clients.clear
      end
    end
  end
end