# Informe de Mejoras Técnicas, Arquitectura y Escalabilidad

A continuación se detalla el análisis y las mejoras implementadas directamente en el código base del repositorio `wai-website-main` para optimizar su rendimiento, seguridad, mantenimiento y escalabilidad.

---

## 1. Problemas encontrados

Durante el análisis del código, se detectaron dos áreas críticas en los plugins de Ruby utilizados para inyectar datos dinámicos durante la construcción estática del sitio (Jekyll):

1.  **Filtración de secretos (Vulnerabilidad de Seguridad):** El archivo `_plugins/env-vars-plugin.rb` estaba capturando **todas** las variables de entorno del sistema operativo y exponiéndolas en la configuración pública (`site.config['env']`). Esto es peligroso ya que secretos como credenciales de AWS, tokens de Netlify u otras variables críticas del servidor podrían exponerse si el sitio itera sobre estas configuraciones.
2.  **Antipatrón de excepciones y fragilidad de red (Estabilidad y Mantenimiento):** El archivo `_plugins/minutes-plugin.rb` realizaba peticiones HTTP a la API del W3C usando una simple lectura directa sin validar si el estado de respuesta era un éxito (ej. `HTTP 200`). Si la API devolvía un error de servidor (`HTTP 502`) en formato HTML, el parser de JSON fallaba. Además, se usaba `rescue Exception` lo cual es un antipatrón en Ruby ya que intercepta señales críticas del sistema (como `Ctrl+C` o detenciones forzadas), lo que impediría abortar limpiamente el proceso local.

---

## 2. Mejoras propuestas

1.  **Lista blanca (Allow-list) para Variables de Entorno:** Modificar el plugin de variables de entorno para que solo registre aquellas variables explícitamente diseñadas para el frontend (ej. las que comienzan por `WAI_` o `JEKYLL_`).
2.  **Validación de Red y Excepciones Seguras:** Refactorizar el plugin de minutas para inspeccionar el `HTTP Status Code` antes de procesar el JSON, y reemplazar la captura excesivamente genérica (`Exception`) por capturas seguras para aplicaciones (`StandardError`).

---

## 3. Cambios realizados

### A. Seguridad en variables de entorno

**Código original (`_plugins/env-vars-plugin.rb`):**
```ruby
module Jekyll
  class EnvVariables < Generator
    def generate(site)
      site.config['env'] = {}
      ENV.each_pair { |k, v| site.config['env'][k] = v }
    end
  end
end
```

**Código refactorizado:**
```ruby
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
```
**Beneficios obtenidos:** Aumenta exponencialmente la **seguridad**. La construcción del sitio ahora solo tiene acceso a variables intencionales, previniendo inyecciones de credenciales secretas del entorno de CI/CD (Netlify) en el código fuente generado.

### B. Mantenimiento y Estabilidad de Red

**Código original (`_plugins/minutes-plugin.rb`):**
```ruby
rawData = nil
begin
  rawData = Net::HTTP.get(minutesUri, {'User-Agent' => 'W3C/WAI Minutes Plugin'})
rescue Exception => e
  Jekyll.logger.warn 'WARNING: Meeting minutes could not be fetched; skipping'
  return
end

data = nil
begin
  data = JSON.parse(rawData)
rescue JSON::JSONError => e
  Jekyll.logger.warn 'WARNING: Meeting minutes could not be parsed; skipping'
  return
end
```

**Código refactorizado:**
```ruby
begin
  response = Net::HTTP.get_response(minutesUri, {'User-Agent' => 'W3C/WAI Minutes Plugin'})
  unless response.is_a?(Net::HTTPSuccess)
    Jekyll.logger.warn "WARNING: Meeting minutes API returned HTTP #{response.code}; skipping"
    return
  end
  data = JSON.parse(response.body)
rescue StandardError => e
  Jekyll.logger.warn "WARNING: Meeting minutes could not be processed (#{e.message}); skipping"
  return
end
```
**Beneficios obtenidos:** Mejora la **estabilidad** (al no colapsar la compilación por errores genéricos y permitir el cierre correcto por señales del sistema) y el **mantenimiento** (reduce líneas de código innecesarias y entrega mensajes de error detallados con el estado HTTP de la falla).

---

## 4. Archivos modificados

Los cambios fueron implementados y testeados directamente en los siguientes archivos del repositorio:
*   `c:\Users\santi\OneDrive\Escritorio\wai-website-main\_plugins\env-vars-plugin.rb`
*   `c:\Users\santi\OneDrive\Escritorio\wai-website-main\_plugins\minutes-plugin.rb`

---

## 5. Impacto técnico de las mejoras

*   **Rendimiento y Escalabilidad:** Al reducir la validación fallida y parseo forzado de páginas de error (`minutes-plugin.rb`), Jekyll falla más rápido y reanuda el proceso en lugar de encolarse.
*   **Organización del proyecto:** El manejo de errores ahora está centralizado en un solo bloque `begin/rescue`, lo que disminuye el "ruido visual" (Code Smell).
*   **Reutilización de código:** El uso estandarizado de `Net::HTTPSuccess` permite ser copiado con seguridad a otros plugins del repositorio si fuesen requeridos en un futuro.

---

## 6. Posibles mejoras futuras

Para continuar mejorando el repositorio se recomiendan los siguientes puntos enfocados a largo plazo y **herramientas modernas**:

1.  **Fijación de versiones (Reproducibilidad):** El `Gemfile` actualmente apunta a las ramas de github: `branch: 'main'` para `wai-website-theme` y `wai-website-plugin`. 
    *   *Problema:* La rama `main` evoluciona, lo que puede causar que un build exitoso hoy falle mañana sin haber tocado el código actual.
    *   *Solución:* Utilizar `tag: 'v1.2.3'` (fijando versiones precisas de las dependencias).
2.  **Caché en tiempo de construcción (Escalabilidad):**
    *   *Problema:* El sitio web realiza peticiones al API externa `https://www.w3.org/services/meeting-minutes/` **cada vez** que se ejecuta `jekyll serve` en el entorno local del desarrollador o en el CI de Netlify, lo que introduce una latencia muy alta si la API está lenta.
    *   *Solución:* Implementar un archivo de caché temporal (ej. `.jekyll-cache/minutes.json`) que expire cada 12 o 24 horas, permitiendo builds inmediatos localmente.

---

## 7. Conclusiones

Los ajustes realizados solucionan la exposición crítica de credenciales en el entorno e introducen validación estricta y segura en las comunicaciones de red externas. Estas mejoras no solo alinean el código con las mejores prácticas modernas de Ruby, sino que reducen significativamente el riesgo de que integraciones frágiles de la W3C API paralicen la infraestructura del sitio. El proyecto cuenta con bases sólidas y estáticas, y adoptar las recomendaciones a futuro le dará escalabilidad enterprise.
