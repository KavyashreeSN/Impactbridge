FROM node:22-alpine AS build
WORKDIR /app
COPY package*.json ./
RUN npm ci
COPY . .
ARG VITE_API_URL
ARG VITE_RAZORPAY_KEY_ID
ARG VITE_INTERNET_IDENTITY_URL=https://identity.ic0.app
ENV VITE_API_URL=$VITE_API_URL VITE_RAZORPAY_KEY_ID=$VITE_RAZORPAY_KEY_ID VITE_INTERNET_IDENTITY_URL=$VITE_INTERNET_IDENTITY_URL
RUN npm run build

FROM nginx:1.27-alpine
COPY --from=build /app/dist /usr/share/nginx/html
COPY nginx.conf /etc/nginx/conf.d/default.conf
EXPOSE 80
