import cv2
import grpc
import numpy as np
import pytest
from insightface.data import get_image

import server
from matiapay.backend.face.v1 import face_pb2, face_pb2_grpc
from matiapay.common.v1 import common_pb2

needs_models = pytest.mark.skipif(
    not (server.MODELS / "buffalo_l").is_dir(), reason="models are not downloaded: task face:models"
)


def test_liveness_window():
    # Centred: 2.7 times the 100 px box around its centre.
    assert server.liveness_window(1000, 1000, (450, 450, 550, 550), 2.7) == (365, 365, 635, 635)
    # In a corner: shifted inside the image, not cut, so the patch keeps its size.
    assert server.liveness_window(1000, 1000, (-5, 0, 95, 100), 2.7) == (0, 0, 270, 270)
    assert server.liveness_window(1000, 1000, (900, 900, 1000, 1000), 2.7) == (729, 729, 999, 999)
    # Face bigger than the image allows: the scale shrinks to fit.
    assert server.liveness_window(300, 400, (50, 100, 250, 300), 4.0) == (0, 50, 299, 349)


def test_depth_score():
    h, w = 480, 640
    ys, xs = np.mgrid[0:h, 0:w].astype(np.float32)
    box = (220, 140, 420, 340)
    flat = np.full((h, w), 0.5, np.float32)
    tilted = 0.5 + 0.0005 * xs + 0.0002 * ys
    # A nose-sized 2.5 cm bump on a surface that curves away like a head.
    face = 0.5 + 0.00002 * ((xs - 320) ** 2 + (ys - 240) ** 2) / 10 - 0.025 * np.exp(
        -((xs - 320) ** 2 + (ys - 240) ** 2) / (2 * 15**2)
    )
    holes = np.full((h, w), np.nan, np.float32)

    assert server.depth_score(flat, box, w, h) < 0.01
    assert server.depth_score(tilted, box, w, h) < 0.01
    assert server.depth_score(face, box, w, h) > 0.5
    assert server.depth_score(holes, box, w, h) == 0.0
    # The depth map is smaller than the image: the box is scaled to it.
    assert server.depth_score(face[::2, ::2], [2 * v for v in box], 2 * w, 2 * h) > 0.5


@pytest.fixture(scope="module")
def stub():
    grpc_server, port = server.serve("127.0.0.1:0")
    with grpc.insecure_channel(f"127.0.0.1:{port}") as channel:
        yield face_pb2_grpc.FaceServiceStub(channel)
    grpc_server.stop(None)


def encode(img, ext=".jpg"):
    return cv2.imencode(ext, img)[1].tobytes()


@needs_models
def test_analyze(stub):
    group = get_image("t1")  # insightface's sample: six people
    h, w = group.shape[:2]
    flat = common_pb2.DepthMap(width=w // 2, height=h // 2, data=np.full((h // 2, w // 2), 0.5, "<f2").tobytes())
    response = stub.Analyze(
        face_pb2.AnalyzeRequest(
            images=[
                face_pb2.Image(data=encode(group), depth=flat),
                face_pb2.Image(data=encode(np.zeros((480, 640, 3), np.uint8), ".png")),
                face_pb2.Image(data=encode(cv2.resize(group, None, fx=0.7, fy=0.7))),
            ],
            check_liveness=True,
        )
    )

    assert response.embedding_model == server.EMBEDDING_MODEL
    assert response.liveness_model == server.LIVENESS_MODEL
    faces, blank, small = (result.faces for result in response.results)
    assert len(faces) == 6 and len(blank) == 0 and len(small) == 6
    for face in faces:
        assert 0 <= face.box.x_min < face.box.x_max <= w and 0 <= face.box.y_min < face.box.y_max <= h
        assert face.detection_score > 0.5
        assert len(face.embedding) == 512
        assert np.linalg.norm(face.embedding) == pytest.approx(1, abs=1e-4)
        assert 0 <= face.liveness_score <= 1
        assert face.depth_score < 0.01  # the depth map is a flat wall
    assert not small[0].HasField("depth_score")

    # Embeddings tell the six people apart and recognise each one in the resized copy.
    similarity = np.array([f.embedding for f in faces]) @ np.array([f.embedding for f in small]).T
    assert similarity.max(axis=1).min() > 0.8
    assert np.sort(similarity, axis=1)[:, -2].max() < 0.4


@needs_models
def test_analyze_without_liveness(stub):
    response = stub.Analyze(face_pb2.AnalyzeRequest(images=[face_pb2.Image(data=encode(get_image("t1")))]))
    assert response.liveness_model == ""
    assert not response.results[0].faces[0].HasField("liveness_score")


@needs_models
@pytest.mark.parametrize(
    "images",
    [
        [],
        [face_pb2.Image()],
        [face_pb2.Image(data=b"not an image")],
        [face_pb2.Image(data=encode(np.zeros((480, 640, 3), np.uint8)), depth=common_pb2.DepthMap(width=4, height=3))],
        [
            face_pb2.Image(
                data=encode(np.zeros((480, 640, 3), np.uint8)),
                depth=common_pb2.DepthMap(width=4, height=3, data=bytes(20)),
            )
        ],
        [
            face_pb2.Image(
                data=encode(np.zeros((480, 640, 3), np.uint8)),
                depth=common_pb2.DepthMap(width=3, height=4, data=bytes(24)),
            )
        ],
    ],
    ids=["no images", "empty image", "not an image", "depth without data", "depth size mismatch", "depth rotated"],
)
def test_analyze_rejects_bad_input(stub, images):
    with pytest.raises(grpc.RpcError) as error:
        stub.Analyze(face_pb2.AnalyzeRequest(images=images))
    assert error.value.code() == grpc.StatusCode.INVALID_ARGUMENT
