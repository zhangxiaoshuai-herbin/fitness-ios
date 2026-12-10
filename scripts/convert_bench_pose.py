from pathlib import Path
import hashlib, sys
import coremltools as ct
from coremltools.converters.mil import Builder as mb
import onnx
import numpy as np
from onnx import helper, numpy_helper

src, dst = map(Path, sys.argv[1:])
assert (
    hashlib.sha256(src.read_bytes()).hexdigest()
    == "9aeb635b83f86aea45cf45d85798f7eba1a162de8e0d721c44e54fe5eebaf47d"
)
graph = onnx.load(src).graph


@mb.program(
    input_specs=[mb.TensorSpec(shape=(1, 3, 256, 192))], opset_version=ct.target.iOS17
)
def main(rgb):
    values = {i.name: numpy_helper.to_array(i) for i in graph.initializer}
    values[graph.input[0].name] = rgb
    # Scale before squaring in the two RMS-normalization blocks. The original
    # first sum can exceed 480,000 on a real frame; FP16 max is 65,504.
    norm_scale = None
    for n in graph.node:
        op = n.op_type
        ins = [values[v] if v else None for v in n.input]
        x = ins[0]
        a = {v.name: helper.get_attribute_value(v) for v in n.attribute}
        if op == "Conv":
            top, left, bottom, right = a["pads"]
            v = mb.conv(
                x=x,
                weight=ins[1],
                bias=ins[2] if len(ins) > 2 else None,
                strides=a["strides"],
                dilations=a["dilations"],
                groups=a["group"],
                pad_type="custom",
                pad=[top, bottom, left, right],
            )
        elif n.name in ("Mul_154", "Mul_163"):
            assert op == "Mul" and n.input[0] == n.input[1]
            peak = mb.reduce_max(x=mb.abs(x=x), axes=[2], keep_dims=True)
            norm_scale = mb.maximum(x=peak, y=np.float32(1))
            unit = mb.real_div(x=x, y=norm_scale)
            v = mb.mul(x=unit, y=unit)
        elif n.name in ("Sqrt_156", "Sqrt_165"):
            assert op == "Sqrt" and norm_scale is not None
            v = mb.mul(x=mb.sqrt(x=x), y=norm_scale)
            norm_scale = None
        elif op in ["Mul", "Add", "MatMul", "Div"]:
            v = {"Mul": mb.mul, "Add": mb.add, "MatMul": mb.matmul, "Div": mb.real_div}[
                op
            ](x=x, y=ins[1])
        elif op in ["Sigmoid", "Sqrt", "Relu"]:
            v = {"Sigmoid": mb.sigmoid, "Sqrt": mb.sqrt, "Relu": mb.relu}[op](x=x)
        elif op == "GlobalAveragePool":
            v = mb.reduce_mean(x=x, axes=[2, 3], keep_dims=True)
        elif op == "HardSigmoid":
            v = mb.sigmoid_hard(x=x, alpha=a.get("alpha", 0.2), beta=a.get("beta", 0.5))
        elif op == "MaxPool":
            t, l, b, r = a["pads"]
            v = mb.max_pool(
                x=x,
                kernel_sizes=a["kernel_shape"],
                strides=a["strides"],
                pad_type="custom",
                pad=[t, b, l, r],
            )
        elif op == "Shape":
            v = np.array(x.shape, dtype=np.int32)
        elif op == "Slice":
            assert a == {} and int(ins[3][0]) == 0 and len(x.shape) == 1
            v = x[int(ins[1][0]) : int(ins[2][0])]
        elif op == "Concat":
            v = (
                np.concatenate(ins, axis=a["axis"]).astype(np.int32)
                if all(isinstance(i, np.ndarray) for i in ins)
                else mb.concat(values=ins, axis=a["axis"])
            )
        elif op == "Reshape":
            v = mb.reshape(x=x, shape=ins[1])
        elif op == "ReduceSum":
            v = mb.reduce_sum(x=x, axes=a["axes"], keep_dims=bool(a["keepdims"]))
        elif op == "Clip":
            assert len(ins) < 3 or ins[2] is None
            v = mb.maximum(x=x, y=ins[1])
        elif op == "Split":
            v = mb.split(x=x, axis=a["axis"], split_sizes=a["split"])
        elif op == "Squeeze":
            v = mb.squeeze(x=x, axes=a["axes"])
        elif op == "Unsqueeze":
            v = mb.expand_dims(x=x, axes=a["axes"])
        elif op == "Transpose":
            v = mb.transpose(x=x, perm=a["perm"])
        else:
            raise ValueError(op)
        if op == "Split":
            values.update(zip(n.output, v, strict=True))
        else:
            values[n.output[0]] = v
    return mb.identity(x=values["simcc_x"], name="simcc_x"), mb.identity(
        x=values["simcc_y"], name="simcc_y"
    )


model = ct.convert(
    main,
    convert_to="mlprogram",
    minimum_deployment_target=ct.target.iOS17,
    compute_precision=ct.precision.FLOAT16,
    skip_model_load=True,
)
model.short_description = (
    "RTMPose-s Body7. Single-person pose in a selected crop. Input normalized RGB."
)
model.author = "OpenMMLab (model), Fitness (Core ML conversion)"
model.save(str(dst))
