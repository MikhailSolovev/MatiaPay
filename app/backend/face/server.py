"""Face service: SCRFD detection, ArcFace embedding, MiniFAS liveness, depth relief. Makes no decision."""

import os
from concurrent import futures
from pathlib import Path

import cv2
import grpc
import insightface  # must stay before onnxruntime: importing it switches ONNX Runtime telemetry off
import numpy as np
import onnxruntime
import protovalidate

from matiapay.backend.face.v1 import face_pb2, face_pb2_grpc

MODELS = Path(os.environ.get("FACE_MODELS", Path(__file__).parent / "models"))
EMBEDDING_MODEL = "buffalo_l/w600k_r50"
LIVENESS_MODEL = "minifas/v2+v1se"
# File and crop scale around the face box, as each MiniFAS model was trained.
MINIFAS = [("MiniFASNetV2.onnx", 2.7), ("MiniFASNetV1SE.onnx", 4.0)]
# CPU everywhere: embeddings and scores differ between execution providers.
PROVIDERS = ["CPUExecutionProvider"]
# Several camera frames with depth maps in one request; the gRPC default is 4 MB.
MAX_MESSAGE_BYTES = 64 * 1024 * 1024
# shortcut: plane-fit residual that counts as fully 3D is a guess (a face is ~7 mm on paper),
# calibrate on real TrueDepth captures of faces, prints and screens before the backend thresholds it.
DEPTH_FULL_RELIEF_M = 0.010


def liveness_window(img_w, img_h, box, scale):
    """Window `scale` times the face box, shrunk to fit and shifted to stay inside the image (as MiniFAS was trained)."""
    x0, y0, x1, y1 = box
    w, h = max(x1 - x0, 1.0), max(y1 - y0, 1.0)
    scale = min((img_h - 1) / h, (img_w - 1) / w, scale)
    w, h = w * scale, h * scale
    left = min(max((x0 + x1 - w) / 2, 0), img_w - 1 - w)
    top = min(max((y0 + y1 - h) / 2, 0), img_h - 1 - h)
    return int(left), int(top), int(left + w), int(top + h)


def depth_score(depth, box, img_w, img_h):
    """0 for a flat surface, 1 for face-like relief: RMS distance of the face's depth points from their best-fit plane.

    A plane fit, not a depth range, so a tilted print or screen still scores flat.
    """
    dh, dw = depth.shape
    x0, y0, x1, y1 = box
    # Middle 60% of the box (eyes, nose, mouth): the corners of a face box are background.
    mx, my = 0.2 * (x1 - x0), 0.2 * (y1 - y0)
    xa, xb = (np.clip([x0 + mx, x1 - mx], 0, img_w) * dw / img_w).astype(int)
    ya, yb = (np.clip([y0 + my, y1 - my], 0, img_h) * dh / img_h).astype(int)
    z = depth[ya:yb, xa:xb]
    ys, xs = np.nonzero(np.isfinite(z) & (z > 0))  # TrueDepth marks holes with NaN or 0
    if len(xs) < 50:
        return 0.0
    z = z[ys, xs]
    plane = np.c_[xs, ys, np.ones(len(xs))]
    residual = z - plane @ np.linalg.lstsq(plane, z, rcond=None)[0]
    return float(min(np.sqrt(np.mean(residual**2)) / DEPTH_FULL_RELIEF_M, 1.0))


class FaceService(face_pb2_grpc.FaceServiceServicer):
    def __init__(self):
        if not (MODELS / "buffalo_l").is_dir():
            raise SystemExit(f"no models in {MODELS}: run `task face:models`")
        self.faces = insightface.app.FaceAnalysis(
            name=str(MODELS / "buffalo_l"), allowed_modules=["detection", "recognition"], providers=PROVIDERS
        )
        self.faces.prepare(ctx_id=-1)
        self.minifas = [
            (onnxruntime.InferenceSession(MODELS / name, providers=PROVIDERS), scale) for name, scale in MINIFAS
        ]

    def Analyze(self, request, context):
        results = []
        for i, image in enumerate(request.images):
            # imdecode applies the EXIF orientation: boxes are in the upright image, and so must the depth map be.
            img = cv2.imdecode(np.frombuffer(image.data, np.uint8), cv2.IMREAD_COLOR)
            if img is None:
                context.abort(grpc.StatusCode.INVALID_ARGUMENT, f"images[{i}].data: not a JPEG or PNG")
            img_h, img_w = img.shape[:2]
            depth = None
            if image.HasField("depth"):
                d = image.depth
                # Its size is checked by the contract's rules; a rotated map would score the wrong region, silently.
                if (d.width > d.height) != (img_w > img_h):
                    context.abort(
                        grpc.StatusCode.INVALID_ARGUMENT, f"images[{i}].depth: orientation differs from the image"
                    )
                depth = np.frombuffer(d.data, "<f2").reshape(d.height, d.width).astype(np.float32)
            faces = []
            for found in self.faces.get(img):
                x0, y0, x1, y1 = (float(v) for v in found.bbox)
                face = face_pb2.Face(
                    box=face_pb2.BoundingBox(x_min=x0, y_min=y0, x_max=x1, y_max=y1),
                    detection_score=float(found.det_score),
                    embedding=found.normed_embedding.tolist(),
                )
                if request.check_liveness:
                    face.liveness_score = self._liveness(img, found.bbox)
                if depth is not None:
                    face.depth_score = depth_score(depth, found.bbox, img_w, img_h)
                faces.append(face)
            results.append(face_pb2.ImageResult(faces=faces))
        return face_pb2.AnalyzeResponse(
            results=results,
            embedding_model=EMBEDDING_MODEL,
            liveness_model=LIVENESS_MODEL if request.check_liveness else "",
        )

    def _liveness(self, img, box):
        """Probability the face is real: the "real" class of each MiniFAS model, averaged."""
        img_h, img_w = img.shape[:2]
        real = []
        for session, scale in self.minifas:
            left, top, right, bottom = liveness_window(img_w, img_h, box, scale)
            patch = cv2.resize(img[top : bottom + 1, left : right + 1], (80, 80))
            # The models take BGR, 0..255, NCHW and return logits for (fake, real, fake).
            blob = patch.astype(np.float32).transpose(2, 0, 1)[None]
            logits = session.run(None, {session.get_inputs()[0].name: blob})[0][0]
            probabilities = np.exp(logits - logits.max())
            real.append(probabilities[1] / probabilities.sum())
        return float(np.mean(real))


class ValidationInterceptor(grpc.ServerInterceptor):
    """Rejects a request that breaks a rule written in its contract with INVALID_ARGUMENT (tech 0014)."""

    def intercept_service(self, continuation, handler_call_details):
        handler = continuation(handler_call_details)
        if handler is None or handler.unary_unary is None:
            return handler

        def validated(request, context):
            try:
                protovalidate.validate(request)
            except protovalidate.ValidationError as error:
                context.abort(grpc.StatusCode.INVALID_ARGUMENT, str(error))
            return handler.unary_unary(request, context)

        return handler._replace(unary_unary=validated)


def serve(address):
    # shortcut: one request at a time (insightface models are not documented as thread-safe and
    # ONNX Runtime already uses every core); scale by adding containers, they are stateless.
    server = grpc.server(
        futures.ThreadPoolExecutor(max_workers=1),
        interceptors=[ValidationInterceptor()],
        options=[("grpc.max_receive_message_length", MAX_MESSAGE_BYTES)],
    )
    face_pb2_grpc.add_FaceServiceServicer_to_server(FaceService(), server)
    port = server.add_insecure_port(address)
    server.start()
    return server, port


if __name__ == "__main__":
    # Loopback by default: the service has no authentication. In a container set FACE_ADDR=0.0.0.0:50051.
    server, port = serve(os.environ.get("FACE_ADDR", "127.0.0.1:50051"))
    print(f"face service listening on port {port}", flush=True)
    server.wait_for_termination()
