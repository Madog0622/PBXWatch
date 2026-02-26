FROM node:20-alpine

WORKDIR /app

COPY package.json package-lock.json ./
COPY prisma ./prisma
RUN npm install --omit=dev
RUN npx prisma generate

COPY src ./src
COPY tsconfig.json ./tsconfig.json

RUN npm run build

ENV NODE_ENV=production
EXPOSE 4000

CMD ["node", "dist/index.js"]
