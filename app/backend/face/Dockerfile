# Build from the repo root: the generated gRPC code is in app/proto (tech 0009).

# Models are downloaded at build (tech 0001): the host we deploy to has no folder to mount (tech 0012).
# The checksums are the ones in models.sha256.
FROM python:3.12-slim AS models
ADD --checksum=sha256:80ffe37d8a5940d59a7384c201a2a38d4741f2f3c51eef46ebb28218a7b0ca2f \
    https://github.com/deepinsight/insightface/releases/download/model-zoo/buffalo_l.zip /buffalo_l.zip
ADD --checksum=sha256:b32929adc2d9c34b9486f8c4c7bc97c1b69bc0ea9befefc380e4faae4e463907 \
    https://github.com/yakhyo/face-anti-spoofing/releases/download/weights/MiniFASNetV2.onnx /models/
ADD --checksum=sha256:ebab7f90c7833fbccd46d3a555410e78d969db5438e169b6524be444862b3676 \
    https://github.com/yakhyo/face-anti-spoofing/releases/download/weights/MiniFASNetV1SE.onnx /models/
RUN python -m zipfile -e /buffalo_l.zip /buffalo_l \
 && mkdir /models/buffalo_l \
 && mv /buffalo_l/det_10g.onnx /buffalo_l/w600k_r50.onnx /models/buffalo_l/ \
 && chmod -R a+rX /models  # ADD from a URL writes files only root can read; the service runs as nobody

FROM python:3.12-slim

WORKDIR /app
COPY app/backend/face/requirements.txt .
# insightface pulls in opencv-python, which needs desktop libraries the slim image lacks;
# the headless build is the same cv2 without them. Keep its version equal to requirements.txt.
RUN pip install --no-cache-dir -r requirements.txt \
 && pip uninstall -y opencv-python \
 && pip install --no-cache-dir opencv-python-headless==5.1.0.95
COPY --from=models /models models
COPY app/proto/gen/python /proto
COPY app/backend/face/server.py .

# [::] listens on IPv4 and IPv6: Railway's private network uses both.
ENV PYTHONPATH=/proto FACE_ADDR=[::]:50051 PYTHONUNBUFFERED=1
EXPOSE 50051
USER nobody
CMD ["python", "server.py"]
