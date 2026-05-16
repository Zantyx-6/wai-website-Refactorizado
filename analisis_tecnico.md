# Análisis Técnico del Repositorio WAI Website

A continuación se presenta un análisis técnico detallado del repositorio actual `wai-website-main`, el cual sirve como base para el contenido y el portal web de la Web Accessibility Initiative.

## 1. Información general

*   **Nombre del proyecto:** Web Accessibility Initiative (WAI) Website
*   **Breve descripción del sistema:** Es un proyecto basado en Jekyll utilizado para el desarrollo, compilación y publicación de todo el contenido, recursos y normativas oficiales de accesibilidad web proporcionadas por el W3C.
*   **Objetivo principal de la aplicación:** Brindar a desarrolladores, diseñadores y organizaciones una plataforma de alto rendimiento para acceder a estrategias, estándares y materiales de apoyo orientados a hacer la web más accesible para personas con discapacidades.

---

## 2. Estructura del proyecto

El repositorio sigue la convención estándar y modular de los proyectos basados en **Jekyll**.

### Organización general:
*   **`_data/`**: Contiene archivos de datos estructurados (YAML/JSON) que se consumen en las plantillas y vistas del sitio.
*   **`_includes/` y `_layouts/`**: Almacenan la estructura visual de las páginas y los fragmentos (partials) de código HTML/Liquid para evitar repetición de código.
*   **`_plugins/`**: Contiene extensiones personalizadas de Ruby para ampliar la funcionalidad del generador de sitios estáticos (SSG). 
*   **`collections/` y `pages/`**: Agrupan los diferentes tipos de contenido en Markdown (como noticias, videos, políticas, estándares) que luego son convertidos a HTML.
*   **Arquitectura utilizada:** Generación de Sitios Estáticos (Static Site Generator - SSG). La arquitectura desacopla el contenido (Markdown) de la presentación (Liquid/HTML), compilándose en un build estático previo al despliegue en un CDN.

### Árbol de directorios resumido:
```text
wai-website-main/
├── _config.yml         # Configuración central del sitio
├── Gemfile             # Gestión de dependencias de Ruby
├── README.md           # Documentación del proyecto
├── _data/              # Archivos estáticos de datos (JSON/YAML)
├── _layouts/           # Plantillas principales de la página web
├── _includes/          # Componentes reutilizables (headers, footers)
├── _plugins/           # Extensiones y scripts personalizados en Ruby
├── collections/        # Modelado de contenido (noticias, videos, políticas)
├── pages/              # Archivos Markdown para páginas individuales
└── netlify.toml        # Configuración de despliegue continuo en Netlify
```

---

## 3. Funcionamiento del sistema

### Cómo funciona la aplicación
La aplicación funciona mediante un proceso de compilación donde el motor de **Jekyll** procesa los archivos Markdown (`.md`), lee la configuración de `_config.yml`, inyecta el contenido en los layouts definidos mediante el lenguaje de plantillas **Liquid**, y genera una carpeta de salida estática (`_site`). 

### Flujo principal
1.  **Edición:** Los autores de contenido modifican archivos Markdown.
2.  **Generación de Datos:** Los plugins escritos en Ruby (ej. `minutes-plugin.rb`) se conectan a APIs externas (servicios W3C) para obtener datos en tiempo de construcción.
3.  **Compilación:** Al ejecutar `bundle exec jekyll serve` o durante el CI/CD, Jekyll renderiza el sitio integrando los datos obtenidos, el tema principal (`wai-website-theme`) y el contenido.
4.  **Despliegue:** El directorio estático generado es desplegado en la nube de Netlify, permitiendo una carga ultra rápida al ser servida por CDNs sin necesidad de bases de datos o servidores backend en tiempo real.

### Relación de Componentes
El sistema carece de un backend interactivo y de base de datos relacional tradicional (debido a su naturaleza SSG). El "backend" es en realidad el ecosistema Ruby/Jekyll que se ejecuta en la etapa de build. Se nutre de **servicios externos** (W3C Meeting Minutes API) para consumir datos JSON, que se procesan y serializan como recursos estáticos que el "frontend" HTML/CSS consumirá.

---

## 4. Tecnologías utilizadas

| Tecnología | Función dentro del proyecto |
| :--- | :--- |
| **Ruby** | Lenguaje de programación principal sobre el cual corren el entorno de Jekyll y los plugins personalizados. |
| **Jekyll** | Motor de Generación de Sitios Estáticos (SSG). Convierte Markdown y Liquid en una web navegable. |
| **Liquid** | Motor de plantillas utilizado para estructurar las vistas HTML dinámicamente durante el build. |
| **Kramdown** | Procesador de Markdown predeterminado para compilar y formatear el texto enriquecido. |
| **Bundler** | Gestor de paquetes/dependencias en el ecosistema Ruby, listado en el `Gemfile`. |
| **Netlify** | Plataforma de alojamiento (Hosting/CDN) y CI/CD encargado del despliegue automático del proyecto. |

---

## 5. Análisis de código y mejora

Se ha analizado el archivo: `_plugins/minutes-plugin.rb`, encargado de obtener las minutas de reuniones mediante peticiones a una API del W3C.

### Código original (Fragmento)
```ruby
# _plugins/minutes-plugin.rb (Líneas 16-30)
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

### Problema detectado
1.  **`rescue Exception => e` es un antipatrón en Ruby:** Rescatar de `Exception` intercepta interrupciones del sistema (`SystemExit`, `SignalException` como `Ctrl+C`), impidiendo detener el servidor limpiamente si algo se congela.
2.  **Validación nula de respuesta HTTP:** Se usa `Net::HTTP.get` el cual retorna directamente un string. Si la API falla y devuelve un estado `500` o `404` con contenido HTML, no se lanza una excepción de red, pero el sistema intentará forzosamente parsearlo como JSON y fallará silenciosamente más abajo.
3.  **Excepción JSON obsoleta:** `JSON::JSONError` no es la forma estándar de atrapar errores de parseo en versiones modernas de Ruby (`JSON::ParserError`).

### Riesgos
Si el endpoint del W3C cambia, falla u ocurre un timeout, la compilación de Jekyll podría retrasarse significativamente o procesar datos malformados que pueden afectar la estructura visual de las plantillas finales.

---

## 6. Refactorización

### Código refactorizado
```ruby
require 'json'
require 'net/http'
require 'uri'

module Jekyll
  class MinutesFetcher < Generator
    def generate(site)
      # ... [Setup de configuración] ...

      begin
        # 1. Utilizar get_response para poder auditar el HTTP status code
        response = Net::HTTP.get_response(minutesUri, { 'User-Agent' => 'W3C/WAI Minutes Plugin' })
        
        # 2. Validar que la respuesta sea un éxito HTTP 2xx antes de parsear
        unless response.is_a?(Net::HTTPSuccess)
          Jekyll.logger.warn "WARNING: Minutes API returned HTTP #{response.code}; skipping"
          return
        end
        
        # 3. Parsear directamente la respuesta válida
        data = JSON.parse(response.body)
        
      rescue StandardError => e
        # 4. Capturar solo StandardError (incluye errores de Red y JSON::ParserError),
        #    dejando libres las excepciones críticas a nivel del SO.
        Jekyll.logger.warn "WARNING: Minutes could not be processed (#{e.message}); skipping"
        return
      end

      # ... [Procesamiento del JSON data] ...
```

### Explicación de los cambios realizados
*   Se sustituyó `Net::HTTP.get` por `Net::HTTP.get_response` lo que permite inspeccionar la cabecera `response.code` mediante `is_a?(Net::HTTPSuccess)`. 
*   Se unificaron los bloques `begin/rescue` que interceptaban la red y el JSON, limpiando la estructura.
*   Se cambió `rescue Exception` por `rescue StandardError`.

### Beneficios obtenidos
*   **Mantenimiento y Estabilidad:** El proceso de compilación no bloqueará las interrupciones del teclado de los desarrolladores locales.
*   **Log de errores claro:** Si la API falla, los logs ahora indicarán claramente si fue un error HTTP (ej. "HTTP 502") en lugar de un genérico "Could not be parsed", ahorrando tiempo vital de debuggeo.

---

## 7. Conclusión

### Puntos fuertes
*   **Rendimiento excepcional:** El uso de una arquitectura basada en Static Site Generators (SSG) asegura que no haya tiempos de consulta a base de datos por los usuarios, y evita cualquier vulnerabilidad del servidor (Inyecciones SQL, etc.).
*   **Organización del contenido:** Posee una jerarquía clara donde la separación entre el código Ruby en `_plugins` y los layouts está totalmente limpia. 
*   **CI/CD nativo:** La integración con Netlify garantiza un ecosistema DevOps moderno y sin fricciones.

### Aspectos a mejorar
*   **Manejo de errores en plugins:** Como se evidenció, algunas peticiones externas podrían romperse sin dar feedback directo en consola, dificultando el mantenimiento.
*   **Desacoplamiento del tema:** El código delega el peso visual casi enteramente en un `theme` de RubyGems (`wai-website-theme`), lo que puede hacer muy rígida la actualización de estilos sin tocar un repositorio externo.

### Recomendaciones técnicas
*   **Caché en API:** Almacenar los resultados devueltos por `_plugins/minutes-plugin.rb` localmente con un sistema de caché o una fecha de caducidad. Actualmente, cada vez que un desarrollador lanza `jekyll serve`, el sitio debe consumir toda la API de minutos para compilar, lo que ralentiza fuertemente el "hot-reload" durante el desarrollo local.
*   **Actualización de linters:** Sería recomendable agregar al entorno herramientas de análisis de código estático de Ruby (como `RuboCop`) para prevenir automáticamente el uso de antipatrones como `rescue Exception`.
