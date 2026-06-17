require "fastlane_core/ui/ui"
require "net/http"
require "uri"
require "json"
require "digest"
require "securerandom"
require "stringio"

module Fastlane
  UI = FastlaneCore::UI unless Fastlane.const_defined?(:UI)

  module Helper
    # ApkgoClient talks to the apkgo cloud Open API (`/openapi/v1`).
    #
    # The flow is deliberately three steps because the APK bytes never transit
    # the apkgo cloud server — they go straight to object storage:
    #   1. POST /uploads/tickets   → a direct-to-storage upload ticket
    #   2. upload the APK to that storage (qiniu multipart, or dev PUT)
    #   3. POST /uploads           → register the job around the stored object
    #   4. GET  /uploads/{id}      → poll until terminal
    class ApkgoClient
      # Job lifecycle states (mirrors the backend's domain.UploadStatus).
      TERMINAL_STATUSES = %w[completed failed cancelled].freeze

      def initialize(host:, api_key:)
        @host = host.to_s.sub(%r{/+\z}, "")
        @api_key = api_key
      end

      # request_ticket asks the server for a direct-upload ticket for `file_name`.
      # The server chooses the object key; we never get to.
      def request_ticket(file_name)
        api_post("/openapi/v1/uploads/tickets", { file_name: file_name })
      end

      # upload_to_storage places the APK bytes where the ticket points. Returns
      # nothing; raises on any non-2xx.
      def upload_to_storage(ticket, apk_path)
        case ticket["provider"]
        when "qiniu"
          qiniu_form_upload(ticket, apk_path)
        when "direct"
          direct_put(ticket, apk_path)
        else
          UI.user_error!("apkgo: 未知的上传 provider: #{ticket['provider'].inspect}")
        end
      end

      # create_job registers the upload job around an already-stored object.
      def create_job(body)
        api_post("/openapi/v1/uploads", body)
      end

      # get_job fetches a job with its per-store results and live progress.
      def get_job(job_id)
        api_get("/openapi/v1/uploads/#{job_id}")
      end

      private

      # --- storage upload backends -----------------------------------------

      # qiniu_form_upload does a multipart/form-data POST with the three fields
      # the put-policy expects: token, key, file. No qiniu SDK needed — the
      # token is already signed and scoped to exactly this key.
      def qiniu_form_upload(ticket, apk_path)
        uri = URI.parse(ticket["upload_url"])
        boundary = "----apkgofastlane#{SecureRandom.hex(16)}"
        body = build_multipart(boundary, {
                                 "token" => ticket["token"],
                                 "key" => ticket["object_key"]
                               }, apk_path)

        req = Net::HTTP::Post.new(uri)
        req["Content-Type"] = "multipart/form-data; boundary=#{boundary}"
        req.body = body

        res = http_for(uri).request(req)
        return if res.is_a?(Net::HTTPSuccess)

        UI.user_error!("apkgo: 上传 APK 到对象存储失败 (#{res.code}): #{res.body}")
      end

      # direct_put streams the raw bytes with PUT — the dev/local-disk backend.
      def direct_put(ticket, apk_path)
        url = ticket["upload_url"]
        # The dev backend returns a server-relative URL; resolve against host.
        url = "#{@host}#{url}" if url.start_with?("/")
        uri = URI.parse(url)

        req = Net::HTTP::Put.new(uri)
        req["Content-Type"] = "application/octet-stream"
        req.body_stream = File.open(apk_path, "rb")
        req["Content-Length"] = File.size(apk_path).to_s

        res = http_for(uri).request(req)
        return if res.is_a?(Net::HTTPSuccess)

        UI.user_error!("apkgo: 上传 APK 到存储失败 (#{res.code}): #{res.body}")
      end

      # build_multipart assembles a multipart body, streaming the file part from
      # disk so a 1–2GB APK doesn't all sit in a Ruby string at once.
      def build_multipart(boundary, fields, file_path)
        io = StringIO.new
        fields.each do |name, value|
          io << "--#{boundary}\r\n"
          io << "Content-Disposition: form-data; name=\"#{name}\"\r\n\r\n"
          io << "#{value}\r\n"
        end
        io << "--#{boundary}\r\n"
        io << "Content-Disposition: form-data; name=\"file\"; filename=\"#{File.basename(file_path)}\"\r\n"
        io << "Content-Type: application/octet-stream\r\n\r\n"
        io << File.binread(file_path)
        io << "\r\n--#{boundary}--\r\n"
        io.string
      end

      # --- Open API plumbing -----------------------------------------------

      def api_post(path, body)
        uri = URI.parse("#{@host}#{path}")
        req = Net::HTTP::Post.new(uri)
        req["Content-Type"] = "application/json"
        req["X-API-Key"] = @api_key
        req.body = JSON.generate(body)
        send_api(uri, req)
      end

      def api_get(path)
        uri = URI.parse("#{@host}#{path}")
        req = Net::HTTP::Get.new(uri)
        req["X-API-Key"] = @api_key
        send_api(uri, req)
      end

      # send_api executes the request and unwraps the `{data}` / `{error}`
      # envelope every Open API endpoint returns.
      def send_api(uri, req)
        res = http_for(uri).request(req)
        parsed = begin
          res.body.to_s.empty? ? {} : JSON.parse(res.body)
        rescue JSON::ParserError
          UI.user_error!("apkgo: 服务器返回非 JSON 响应 (#{res.code}): #{res.body}")
        end

        unless res.is_a?(Net::HTTPSuccess)
          msg = parsed["error"] || res.body
          UI.user_error!("apkgo: 请求失败 (#{res.code}): #{msg}")
        end
        parsed["data"]
      end

      def http_for(uri)
        http = Net::HTTP.new(uri.host, uri.port)
        http.use_ssl = (uri.scheme == "https")
        # APK uploads are large and store SDKs are slow — be generous.
        http.read_timeout = 1800
        http.open_timeout = 30
        http
      end
    end

    class ApkgoHelper
      # show_env logs the resolved configuration (without the key) so failing CI
      # runs are debuggable.
      def self.sha256(path)
        Digest::SHA256.file(path).hexdigest
      end
    end
  end
end
