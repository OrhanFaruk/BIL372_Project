import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';

// npm run dev   -> http://localhost:5173 (API istekleri 8080'deki Spring Boot'a yönlendirilir)
// npm run build -> derlenmiş dosyalar backend'in static klasörüne yazılır;
//                  böylece Spring Boot arayüzü de http://localhost:8080 adresinden sunar.
export default defineConfig({
  plugins: [react()],
  server: {
    proxy: { '/api': 'http://localhost:8080' },
  },
  build: {
    outDir: '../backend/src/main/resources/static',
    emptyOutDir: true,
  },
});
