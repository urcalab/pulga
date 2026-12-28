# Deja lista la ficha de Pulga en el App Store: textos, imágenes, edad, precio, países y versión. No envía a revisión.
# Se puede correr de nuevo: solo cambia lo que falta. Uso: ruby -E UTF-8:UTF-8 tienda/appstore.rb <número de build>
# Necesita ASC_KEY_ID, ASC_ISSUER_ID y ASC_KEY_PATH (1Password, «App Store Connect - Wave upload»).
require "digest"
require File.expand_path("~/urcalab/wave/.github/scripts/asc_api")
APP = "6853260455"
VERSION = "1.0.0"
BUILD = ARGV.fetch(0)
SITIO = "https://pulga.urcalab.com"
$fallas = []

def texto(n) = File.read(File.join(__dir__, "textos", "#{n}.txt")).strip
def get(ruta) = AscApi.get!(ruta)["data"]

def paso(nombre, metodo, ruta, cuerpo)
  codigo, r = AscApi.call(metodo, ruta, cuerpo)
  bien = codigo.between?(200, 299)
  puts "#{bien ? "ok   " : "FALLA"} #{nombre} (#{codigo})"
  return r["data"] || true if bien
  $fallas << nombre
  (r["errors"] || []).each { |e| puts "      #{e["title"]}: #{e["detail"]} #{e.dig("source", "pointer")} #{e.dig("meta", "associatedErrors")}" }
  nil
end

def cambiar(nombre, tipo, id, atributos, rel = nil)
  d = {type: tipo, id: id}
  d[:attributes] = atributos if atributos
  d[:relationships] = rel.transform_values { |v| {data: v} } if rel
  paso(nombre, :patch, "/v1/#{tipo}/#{id}", {data: d})
end

def crear(nombre, tipo, atributos, rel)
  paso(nombre, :post, "/v1/#{tipo}", {data: {type: tipo, attributes: atributos, relationships: rel.transform_values { |v| {data: v} }}})
end

# La app y su información
cambiar "contenido propio", "apps", APP, {contentRightsDeclaration: "DOES_NOT_USE_THIRD_PARTY_CONTENT"}
info = get("/v1/apps/#{APP}/appInfos").find { |i| i.dig("attributes", "state") != "READY_FOR_DISTRIBUTION" }
cambiar "categoría Estilo de vida", "appInfos", info["id"], nil, {primaryCategory: {type: "appCategories", id: "LIFESTYLE"}}
get("/v1/appInfos/#{info["id"]}/appInfoLocalizations").each do |l|
  puts "idioma #{l.dig("attributes", "locale")}: #{l.dig("attributes", "name")}"
  cambiar "subtítulo y privacidad", "appInfoLocalizations", l["id"], {subtitle: texto("subtitulo"), privacyPolicyUrl: "#{SITIO}/privacidad"}
end

# Edad: se responde solo lo que Apple pregunta hoy, todo en «no».
edad = get("/v1/appInfos/#{info["id"]}/ageRatingDeclaration")
no = %w[advertising gambling healthOrWellnessTopics lootBox messagingAndChat parentalControls ageAssurance unrestrictedWebAccess userGeneratedContent
  socialMedia datingAndRelationships sharedLocation]
nunca = %w[alcoholTobaccoOrDrugUseOrReferences contests gamblingSimulated gunsOrOtherWeapons horrorOrFearThemes matureOrSuggestiveThemes
  medicalOrTreatmentInformation profanityOrCrudeHumor sexualContentGraphicAndNudity sexualContentOrNudity violenceCartoonOrFantasy
  violenceRealistic violenceRealisticProlongedGraphicOrSadistic]
claves = edad["attributes"].keys
puts "preguntas de edad que no conozco: #{(claves - no - nunca).inspect}"
cambiar "edad", "ageRatingDeclarations", edad["id"], no.to_h { |k| [k, false] }.merge(nunca.to_h { |k| [k, "NONE"] }).slice(*claves)

# La versión
version = get("/v1/apps/#{APP}/appStoreVersions?filter[platform]=IOS&limit=5").first
propios = {versionString: VERSION, copyright: "2026 Wolf Technology SpA", releaseType: "AFTER_APPROVAL"}
version = if version
  puts "versión #{version.dig("attributes", "versionString")}: #{version.dig("attributes", "appStoreState")}"
  cambiar("versión #{VERSION}", "appStoreVersions", version["id"], propios) || version
else
  crear("versión #{VERSION}", "appStoreVersions", propios.merge(platform: "IOS"), {app: {type: "apps", id: APP}})
end
build = get("/v1/builds?filter[app]=#{APP}&filter[version]=#{BUILD}&filter[preReleaseVersion.version]=#{VERSION}").first or abort "no está la build #{BUILD}"
puts "build #{BUILD}: #{build.dig("attributes", "processingState")}, cifrado no exento: #{build.dig("attributes", "usesNonExemptEncryption").inspect}"
paso "build #{BUILD} en la versión", :patch, "/v1/appStoreVersions/#{version["id"]}/relationships/build", {data: {type: "builds", id: build["id"]}}

textos = {description: texto("descripcion"), keywords: texto("claves"), promotionalText: texto("promocion"), supportUrl: SITIO, marketingUrl: SITIO}
loc = get("/v1/appStoreVersions/#{version["id"]}/appStoreVersionLocalizations").find { |l| l.dig("attributes", "locale") == "es-MX" }
loc = loc ? cambiar("textos", "appStoreVersionLocalizations", loc["id"], textos)
  : crear("textos", "appStoreVersionLocalizations", textos.merge(locale: "es-MX"), {appStoreVersion: {type: "appStoreVersions", id: version["id"]}})

# Imágenes de 6,9 pulgadas: Apple las achica para los demás iPhone.
if loc
  set = get("/v1/appStoreVersionLocalizations/#{loc["id"]}/appScreenshotSets").find { |s| s.dig("attributes", "screenshotDisplayType") == "APP_IPHONE_67" }
  set ||= crear("grupo de imágenes", "appScreenshotSets", {screenshotDisplayType: "APP_IPHONE_67"}, {appStoreVersionLocalization: {type: "appStoreVersionLocalizations", id: loc["id"]}})
  puestas = set ? get("/v1/appScreenshotSets/#{set["id"]}/appScreenshots").map { |i| i.dig("attributes", "fileName") } : []
  (set ? Dir[File.join(__dir__, "appstore", "*.png")].sort : []).each do |f|
    next puts("ya estaba #{File.basename(f)}") if puestas.include?(File.basename(f))
    datos = File.binread(f)
    img = crear("reserva #{File.basename(f)}", "appScreenshots", {fileName: File.basename(f), fileSize: datos.bytesize}, {appScreenshotSet: {type: "appScreenshotSets", id: set["id"]}}) or next
    img.dig("attributes", "uploadOperations").each do |o|
      u = URI(o["url"])
      p = Net::HTTP.const_get(o["method"].capitalize).new(u)
      o["requestHeaders"].each { |h| p[h["name"]] = h["value"] }
      p.body = datos.byteslice(o["offset"], o["length"])
      r = Net::HTTP.start(u.host, u.port, use_ssl: true) { |h| h.request(p) }
      $fallas << "subir #{f}" unless r.is_a?(Net::HTTPSuccess)
    end
    cambiar "imagen #{File.basename(f)}", "appScreenshots", img["id"], {uploaded: true, sourceFileChecksum: Digest::MD5.hexdigest(datos)}
  end
end

# Contacto para la revisión: el mismo que ya usa TestFlight.
t = get("/v1/apps/#{APP}/betaAppReviewDetail")["attributes"]
revision = {contactFirstName: t["contactFirstName"], contactLastName: t["contactLastName"], contactPhone: t["contactPhone"],
            contactEmail: t["contactEmail"], demoAccountRequired: false, notes: texto("notas-revision")}
codigo, r = AscApi.call(:get, "/v1/appStoreVersions/#{version["id"]}/appStoreReviewDetail")
if codigo == 200 && r["data"]
  cambiar "contacto y notas", "appStoreReviewDetails", r["data"]["id"], revision
else
  crear "contacto y notas", "appStoreReviewDetails", revision, {appStoreVersion: {type: "appStoreVersions", id: version["id"]}}
end

# Gratis
codigo, r = AscApi.call(:get, "/v1/apps/#{APP}/appPriceSchedule?include=manualPrices")
if codigo == 200 && (r["included"] || []).any?
  puts "ya tenía precio"
else
  gratis = get("/v1/apps/#{APP}/appPricePoints?filter[territory]=USA&limit=50").find { |p| p.dig("attributes", "customerPrice").to_f.zero? }
  paso "gratis", :post, "/v1/appPriceSchedules", {
    data: {type: "appPriceSchedules", relationships: {app: {data: {type: "apps", id: APP}}, baseTerritory: {data: {type: "territories", id: "USA"}},
                                                      manualPrices: {data: [{type: "appPrices", id: "${gratis}"}]}}},
    included: [{type: "appPrices", id: "${gratis}", attributes: {startDate: nil}, relationships: {appPricePoint: {data: {type: "appPricePoints", id: gratis["id"]}}}}]
  }
end

# Todos los países menos China continental, que pide un registro propio.
codigo, r = AscApi.call(:get, "/v1/apps/#{APP}/appAvailabilityV2")
if codigo == 200 && r["data"]
  puts "ya tenía países"
else
  paises = get("/v1/territories?limit=200").map { |x| x["id"] }
  puts "países: #{paises.size - 1} y China continental apagada"
  paso "países", :post, "/v2/appAvailabilities", {
    data: {type: "appAvailabilities", attributes: {availableInNewTerritories: true}, relationships: {
      app: {data: {type: "apps", id: APP}}, territoryAvailabilities: {data: paises.map { |x| {type: "territoryAvailabilities", id: "${#{x}}"} }}
    }},
    included: paises.map { |x| {type: "territoryAvailabilities", id: "${#{x}}", attributes: {available: x != "CHN"}, relationships: {territory: {data: {type: "territories", id: x}}}} }
  }
end

# Cómo quedó, leído de vuelta
i = get("/v1/apps/#{APP}/appInfos").first["attributes"]
puts "", "edad: #{i["appStoreAgeRating"] || i["ageRatingV2"] || i.keys.grep(/age/i).to_h { |k| [k, i[k]] }}; estado: #{get("/v1/appStoreVersions/#{version["id"]}").dig("attributes", "appStoreState")}"
puts "imágenes: #{get("/v1/appScreenshotSets/#{set["id"]}/appScreenshots").map { |x| [x.dig("attributes", "fileName"), x.dig("attributes", "assetDeliveryState", "state")].join(" ") }.join(", ")}" if set
get("/v1/builds?filter[app]=#{APP}").each do |x|
  d = AscApi.get!("/v1/builds/#{x["id"]}/buildBetaDetail").dig("data", "attributes")
  puts "TestFlight #{x.dig("attributes", "version")}: externa #{d["externalBuildState"]}"
end
puts $fallas.empty? ? "TODO LISTO, falta privacidad y enviar" : "FALLARON: #{$fallas.join(", ")}"
