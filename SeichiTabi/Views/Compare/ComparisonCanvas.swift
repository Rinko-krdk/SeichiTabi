import SwiftUI

struct ComparisonCanvas: View {
    var reference: UIImage
    var photo: UIImage
    let width: CGFloat
    let state: ComparePhotosState
    let place: String
    let work: String?
    let capture: ComparisonImageData.CaptureMetadata
    var cropEditor: Binding<ComparisonCrop>? = nil
    var photoRatio: CGFloat { photo.size.height / photo.size.width }
    var referenceRatio: CGFloat { reference.size.height / reference.size.width }

    var body: some View {
        let referenceFirst = state.imageOrder == .referenceFirst
        VStack(spacing: 0) {
            if referenceFirst { picture(reference) } else { realPhoto }
            Color.white.frame(height: width * 0.0015)
            if referenceFirst { realPhoto } else { picture(reference) }
            information
        }
        .frame(width: width)
        .background(Color.black)
        .environment(\.dynamicTypeSize, .medium)
    }

    var information: some View {
        VStack(spacing: 0) {
            if state.includesFooter { footer }
        }
        .frame(width: width)
        .background(Color.black)
        .environment(\.dynamicTypeSize, .medium)
    }

    private var realPhoto: some View {
        let geometry = state.crop.geometry(photoRatio: photoRatio, referenceRatio: referenceRatio)
        return Image(uiImage: photo)
            .resizable()
            .allowedDynamicRange(.high)
            .frame(width: width * geometry.imageWidth, height: width * geometry.imageHeight)
            .offset(x: width * geometry.offset.x, y: width * geometry.offset.y)
            .frame(width: width, height: width * geometry.height)
            .clipped()
            .overlay {
                if let cropEditor {
                    ComparisonCropControls(crop: cropEditor, width: width,
                                           photoRatio: photoRatio, referenceRatio: referenceRatio)
                }
            }
    }

    private func picture(_ image: UIImage) -> some View {
        Image(uiImage: image)
            .resizable()
            .frame(width: width, height: width * image.size.height / image.size.width)
    }

    private var footer: some View {
        let hasCapture = capture.date != nil || capture.camera != nil
        let padding = width * 0.04
        let gap = width * 0.022
        let innerWidth = width - 2 * padding
        let leftWidth = hasCapture ? (innerWidth - 2 * gap - 1) * 0.60 : innerWidth
        return HStack(spacing: gap) {
            VStack(alignment: .leading, spacing: width * 0.008) {
                Text(place)
                    .font(.system(size: width * 0.036, weight: .semibold))
                    .foregroundStyle(.white)
                if let work, !work.isEmpty {
                    Text(work).font(.system(size: width * 0.027))
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: leftWidth - gap, alignment: .leading)
            .padding(.leading, gap)
            .overlay(alignment: .leading) {
                Color(red: 0.88, green: 0.58, blue: 0.66)
                    .frame(width: width * 0.006)
            }

            if hasCapture {
                Color.white.opacity(0.22)
                    .frame(width: 1, height: width * 0.07)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: width * 0.008) {
                    if let date = capture.date {
                        captureRow(date, icon: "calendar", size: width * 0.027)
                    }
                    if let camera = capture.camera {
                        captureRow(camera, icon: "camera", size: width * 0.022)
                    }
                }
                .frame(width: innerWidth - leftWidth - 2 * gap - 1, alignment: .leading)
            }
        }
        .foregroundStyle(Color(white: 0.78))
        .padding(.horizontal, padding)
        .padding(.vertical, width * 0.022)
        .frame(minHeight: width * 0.125)
        .background(Color(red: 0.085, green: 0.085, blue: 0.09))
    }

    private func captureRow(_ text: String, icon: String, size: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: width * 0.012) {
            Image(systemName: icon)
                .font(.system(size: width * 0.023))
                .frame(width: width * 0.033, alignment: .leading)
            Text(text)
                .font(.system(size: size))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
