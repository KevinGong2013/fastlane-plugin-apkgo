require "spec_helper"
require "tempfile"

describe Fastlane::Actions::UploadToApkgoAction do
  let(:host) { "https://apkgo.example.test" }
  let(:api_key) { "apkgo_testkey000000000000000000000000000000000000" }
  let(:apk) do
    f = Tempfile.new(["app", ".apk"])
    f.write("APKBYTES")
    f.flush
    f
  end

  after { apk.close! }

  def stub_ticket
    stub_request(:post, "#{host}/openapi/v1/uploads/tickets")
      .with(headers: { "X-API-Key" => api_key })
      .to_return(
        status: 200,
        headers: { "Content-Type" => "application/json" },
        body: {
          data: {
            "provider" => "qiniu",
            "object_key" => "apks/org/incoming/uuid-app.apk",
            "upload_url" => "https://up.qiniup.test/",
            "token" => "qiniu-token"
          }
        }.to_json
      )
  end

  def stub_storage
    stub_request(:post, "https://up.qiniup.test/").to_return(status: 200, body: '{"hash":"x"}')
  end

  def stub_create(target_stores: [{ "store_name" => "huawei" }])
    stub_request(:post, "#{host}/openapi/v1/uploads")
      .with(headers: { "X-API-Key" => api_key })
      .to_return(
        status: 202,
        headers: { "Content-Type" => "application/json" },
        body: { data: { "id" => "job-1", "status" => "pending", "target_stores" => target_stores } }.to_json
      )
  end

  def run(extra = {})
    config = FastlaneCore::Configuration.create(
      described_class.available_options,
      { api_key: api_key, apk: apk.path, host: host, wait: false }.merge(extra)
    )
    described_class.run(config)
  end

  it "runs the three-step flow and returns the job" do
    ticket = stub_ticket
    storage = stub_storage
    create = stub_create

    job = run(package_name: "com.example.app", stores: ["huawei"])

    expect(ticket).to have_been_requested
    expect(storage).to have_been_requested
    expect(create).to have_been_requested
    expect(job["id"]).to eq("job-1")
  end

  it "sends object_key, sha256 and target_stores in the create body" do
    stub_ticket
    stub_storage
    create = stub_request(:post, "#{host}/openapi/v1/uploads").to_return(
      status: 202, headers: { "Content-Type" => "application/json" },
      body: { data: { "id" => "job-2", "status" => "pending" } }.to_json
    )

    run(package_name: "com.example.app", stores: ["huawei", "xiaomi"])

    expect(create.with do |req|
      body = JSON.parse(req.body)
      body["object_key"] == "apks/org/incoming/uuid-app.apk" &&
        body["package_name"] == "com.example.app" &&
        body["target_stores"] == ["huawei", "xiaomi"] &&
        body["sha256"].is_a?(String) && body["sha256"].length == 64
    end).to have_been_requested
  end

  it "polls until terminal and succeeds when all stores pass" do
    stub_ticket
    stub_storage
    stub_create

    stub_request(:get, "#{host}/openapi/v1/uploads/job-1")
      .to_return(
        { status: 200, headers: { "Content-Type" => "application/json" }, body: { data: { "id" => "job-1", "status" => "processing" } }.to_json },
        { status: 200, headers: { "Content-Type" => "application/json" }, body: { data: { "id" => "job-1", "status" => "completed", "results" => [{ "store_name" => "huawei", "success" => true }] } }.to_json }
      )

    job = run(package_name: "com.example.app", stores: ["huawei"], wait: true, poll_interval: 0)
    expect(job["status"]).to eq("completed")
  end

  it "fails the lane when a store fails" do
    stub_ticket
    stub_storage
    stub_create

    stub_request(:get, "#{host}/openapi/v1/uploads/job-1").to_return(
      status: 200, headers: { "Content-Type" => "application/json" },
      body: { data: { "id" => "job-1", "status" => "failed", "results" => [{ "store_name" => "huawei", "success" => false, "error" => "auth" }] } }.to_json
    )

    expect do
      run(package_name: "com.example.app", stores: ["huawei"], wait: true, poll_interval: 0)
    end.to raise_error(FastlaneCore::Interface::FastlaneError, /失败商店: huawei/)
  end

  it "surfaces Open API errors" do
    stub_request(:post, "#{host}/openapi/v1/uploads/tickets").to_return(
      status: 403, headers: { "Content-Type" => "application/json" },
      body: { error: "api key missing permission: upload" }.to_json
    )

    expect do
      run(package_name: "com.example.app")
    end.to raise_error(FastlaneCore::Interface::FastlaneError, /api key missing permission/)
  end
end
