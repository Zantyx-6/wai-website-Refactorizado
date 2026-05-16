module Jekyll
  class EnvVariables < Generator
    def generate(site)
      site.config['env'] = {}
      # Mejora de Seguridad: Filtrar las variables de entorno para evitar filtraciones de tokens del sistema
      ENV.each_pair do |k, v| 
        if k.start_with?('WAI_') || k.start_with?('JEKYLL_') || k == 'NODE_ENV'
          site.config['env'][k] = v
        end
      end
    end
  end
end