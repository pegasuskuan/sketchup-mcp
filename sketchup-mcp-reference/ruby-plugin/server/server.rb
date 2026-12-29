# frozen_string_literal: true

module SU_MCP
  module Server
    class Server
      attr_reader :port, :running, :timer_id

      def initialize(port = Config::DEFAULT_PORT)
        @port = port
        @server = nil
        @running = false
        @timer_id = nil

        @connection_manager = ConnectionManager.new
        @router = Router.new
        @protocol = ProtocolHandler.new(@router)
        @logger = Utils::Logger.new("MCP::Server")
      end

      def start
        return if @running

        @server = TCPServer.new("127.0.0.1", @port)
        @server.setsockopt(Socket::SOL_SOCKET, Socket::SO_REUSEADDR, true)
        @running = true
        @connection_manager = ConnectionManager.new

        @logger.info("Starting MCP server on 127.0.0.1:#{@port}")

        @timer_id = UI.start_timer(Config::TIMER_INTERVAL, true) do
          tick
        end

        @logger.info("Server started and listening")
      rescue StandardError => e
        @logger.error("Server start error: #{e.message}")
        stop
        raise
      end

      def stop
        return unless @running

        @logger.info("Stopping server...")
        @running = false

        if @timer_id
          UI.stop_timer(@timer_id)
          @timer_id = nil
        end

        @connection_manager.close_all

        if @server
          @server.close rescue nil
          @server = nil
        end

        @logger.info("Server stopped")
      end

      # 取得連線中的客戶端數量
      def client_count
        @connection_manager.size
      end

      # 取得客戶端詳細資訊
      def client_info
        clients = []
        @connection_manager.each do |conn|
          next if conn.closed?
          idle = Time.now - conn.last_activity
          peer = conn.socket.peeraddr[2] rescue "unknown"
          clients << {
            peer: peer,
            state: conn.closed? ? "closed" : "active",
            idle_time: idle.to_i,
            buffer_size: conn.buffer.bytesize
          }
        end
        clients
      end

      private

      def tick
        return unless @running

        # Accept new connections
        accept_new_connections

        # Process existing clients
        process_clients

        # Cleanup timed out connections
        @connection_manager.cleanup_timed_out

        # Compact closed connections
        @connection_manager.compact!
      rescue StandardError => e
        @logger.error("Tick error: #{e.message}")
      end

      def accept_new_connections
        begin
          conn = @server.accept_nonblock
          @connection_manager.add(conn)
        rescue IO::WaitReadable, Errno::EAGAIN
          # No pending connections
        rescue StandardError => e
          @logger.error("Accept error: #{e.message}")
        end
      end

      def process_clients
        @connection_manager.each do |conn|
          next if conn.closed?

          # Read data
          data = conn.read_nonblock
          next unless data

          conn.append_buffer(data)

          # Process complete lines
          conn.extract_lines.each do |line|
            process_line(conn, line)
          end
        end
      end

      def process_line(conn, line)
        request = JSON.parse(line)
        response = @protocol.handle_request(request)

        # Notification 不回應
        return if response.nil?

        response_json = response.to_json + "\n"
        conn.write(response_json)
      rescue JSON::ParserError => e
        @logger.warn("JSON parse error: #{e.message}")
        error_response = {
          jsonrpc: "2.0",
          error: { code: -32700, message: "Parse error" },
          id: nil
        }.to_json + "\n"
        conn.write(error_response)
      rescue StandardError => e
        @logger.error("Line processing error: #{e.message}")
        error_response = {
          jsonrpc: "2.0",
          error: { code: -32603, message: e.message },
          id: nil
        }.to_json + "\n"
        conn.write(error_response)
      end
    end
  end
end